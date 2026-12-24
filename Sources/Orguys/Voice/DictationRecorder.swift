import AppKit
import AVFoundation
import Foundation
import Observation
import Speech

/// Live German speech-to-text with macOS's own on-device recogniser (SpeechAnalyzer, macOS 26).
/// Audio never leaves the Mac. The first time, macOS may fetch its German speech model once, like the translation languages.
///
/// Privacy: a recording that started by itself (opening the dictation) only runs while orguys is the active app.
/// A recording started with the record button keeps running when you switch to another app or window, so you can
/// read along elsewhere; macOS shows its microphone indicator and the Dock icon shows "REC" meanwhile, and it stops
/// after `backgroundLimit`. Locking the screen, sleep or a user switch always stop at once.
/// What was recognised so far is kept.
@MainActor @Observable
final class DictationRecorder {
    enum State: Equatable { case idle, preparing(String), listening, finishing, failed(String) }

    private(set) var state: State = .idle
    /// Finished sentences.
    private(set) var finalText = ""
    /// The words still being recognised (may change).
    private(set) var liveText = ""
    /// Microphone level 0…1 for the animation.
    private(set) var level: Double = 0

    var transcript: String { (finalText + " " + liveText).trimmingCharacters(in: .whitespaces) }
    var isRunning: Bool { state == .listening || state == .finishing || { if case .preparing = state { return true }; return false }() }

    /// Why the last recording was stopped automatically (shown in the sheet), nil otherwise.
    private(set) var notice: String?
    /// Text recognised before an automatic stop, for the sheet to keep. Read once with `takeInterruptedText()`.
    private var interruptedText: String?
    /// Counts automatic stops, so the sheet notices one (and then takes the text).
    private(set) var interruptions = 0

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    /// Bumped by every teardown: a start that is still preparing sees it and never opens the microphone.
    private var generation = 0
    private var guardTokens: [(NotificationCenter, NSObjectProtocol)] = []
    /// Started by pressing the record button: may continue while orguys is in the background.
    private(set) var explicit = false
    /// Longest a recording runs while orguys is not in front.
    static let backgroundLimit: Duration = .seconds(10 * 60)
    private var backgroundTimer: Task<Void, Never>?

    /// orguys is the app in front (and not hidden). The microphone may only run then.
    private var inFront: Bool { NSApp.isActive && !NSApp.isHidden }

    func takeInterruptedText() -> String? {
        defer { interruptedText = nil }
        return interruptedText
    }

    /// `explicit`: the user pressed the record button (only then may the recording continue in the background).
    func start(explicit: Bool = false) async {
        guard !isRunning else { return }
        // Starting always needs orguys in front, also for a pressed button.
        guard inFront else { notice = "Das Mikrofon startet nur, wenn orguys im Vordergrund ist."; return }
        self.explicit = explicit
        generation += 1
        let my = generation
        finalText = ""; liveText = ""; notice = nil; interruptedText = nil
        state = .preparing("Mikrofon …")
        installGuards()
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard generation == my else { return }
        guard granted else {
            removeGuards()
            state = .failed("orguys darf das Mikrofon nicht nutzen. Erlaube es in den Systemeinstellungen › Datenschutz › Mikrofon.")
            return
        }
        let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "de-DE"))
        guard generation == my else { return }
        guard let locale = supported else {
            removeGuards()
            state = .failed("Diese macOS-Version erkennt kein Deutsch auf dem Gerät.")
            return
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        do {
            if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                state = .preparing("macOS lädt einmalig die deutsche Spracherkennung …")
                try await install.downloadAndInstall()
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                state = .failed("Kein passendes Audioformat."); return
            }
            try await analyzer.prepareToAnalyze(in: format)
            guard generation == my else { return }
            let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
            self.analyzer = analyzer; self.input = cont

            resultsTask = Task { [weak self] in
                do {
                    for try await r in transcriber.results {
                        let text = String(r.text.characters)
                        await MainActor.run {
                            guard let self else { return }
                            if r.isFinal {
                                self.finalText = (self.finalText + " " + text).trimmingCharacters(in: .whitespaces)
                                self.liveText = ""
                            } else {
                                self.liveText = text
                            }
                        }
                    }
                } catch {}
            }
            try await analyzer.start(inputSequence: stream)
            // Something stopped us while preparing (left the app, cancelled): never open the microphone then.
            // A pressed record button may open it while you already switched away; it is then marked at once.
            guard generation == my, inFront || explicit else {
                if generation == my { await teardown(); state = .idle }
                return
            }
            try startEngine(format: format, into: cont)
            state = .listening
            if !inFront { wentToBackground() }
        } catch {
            guard generation == my else { return }
            await teardown()
            state = .failed("Spracherkennung startet nicht: \(error.localizedDescription)")
        }
    }

    // MARK: Privacy guards

    private func installGuards() {
        removeGuards()
        let app = NotificationCenter.default
        let ws = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()
        // Always stop: the Mac is left alone or someone else uses it.
        var events: [(NotificationCenter, Notification.Name, String)] = [
            (ws, NSWorkspace.willSleepNotification, "der Mac schlafen geht"),
            (ws, NSWorkspace.screensDidSleepNotification, "der Bildschirm ausging"),
            (ws, NSWorkspace.sessionDidResignActiveNotification, "der Benutzer gewechselt wurde"),
            (dnc, Notification.Name("com.apple.screenIsLocked"), "der Mac gesperrt wurde"),
            (dnc, Notification.Name("com.apple.screensaver.didstart"), "der Bildschirmschoner startete"),
        ]
        if explicit {
            // Pressed by hand: switching apps is fine, but never longer than the limit and always visible.
            for name in [NSApplication.didResignActiveNotification, NSApplication.didHideNotification] {
                let t = app.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wentToBackground() }
                }
                guardTokens.append((app, t))
            }
            let back = app.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cameToFront() }
            }
            guardTokens.append((app, back))
        } else {
            events += [
                (app, NSApplication.didResignActiveNotification, "orguys nicht mehr im Vordergrund war"),
                (app, NSApplication.didHideNotification, "orguys ausgeblendet wurde"),
                (app, NSWindow.didMiniaturizeNotification, "das Fenster minimiert wurde"),
            ]
        }
        for (center, name, reason) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.interrupt(because: reason) }
            }
            guardTokens.append((center, token))
        }
    }

    private func removeGuards() {
        for (center, token) in guardTokens { center.removeObserver(token) }
        guardTokens = []
        cameToFront()
    }

    /// Recording on while orguys is in the background: mark the Dock icon and start the time limit.
    private func wentToBackground() {
        guard isRunning, explicit, backgroundTimer == nil else { return }
        NSApp.dockTile.badgeLabel = "REC"
        let my = generation
        backgroundTimer = Task { [weak self] in
            try? await Task.sleep(for: Self.backgroundLimit)
            guard !Task.isCancelled, let self, self.generation == my else { return }
            self.interrupt(because: "sie 10 Minuten im Hintergrund lief")
        }
    }

    private func cameToFront() {
        backgroundTimer?.cancel(); backgroundTimer = nil
        if NSApp.dockTile.badgeLabel == "REC" { NSApp.dockTile.badgeLabel = nil; NotificationCenter.default.post(name: .orguysDockBadge, object: nil) }
    }

    /// Cuts the microphone at once (synchronously), then finishes recognising what was already heard.
    private func interrupt(because reason: String) {
        guard isRunning else { removeGuards(); return }
        let wasListening = state == .listening
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0); engine = nil
        level = 0
        notice = "Aufnahme gestoppt, weil \(reason)."
        if !wasListening { generation += 1 } // a start still preparing gives up instead of opening the microphone
        Task {
            if wasListening { await stop() } else { await teardown(); state = .idle }
            let kept = transcript
            if !kept.isEmpty { interruptedText = kept }
            interruptions += 1
        }
    }

    private func startEngine(format: AVAudioFormat, into cont: AsyncStream<AnalyzerInput>.Continuation) throws {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        let converter = AVAudioConverter(from: micFormat, to: format)
        node.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { [weak self] buffer, _ in
            // Level for the pulsing ring.
            if let ch = buffer.floatChannelData?[0] {
                var sum: Float = 0
                for i in 0..<Int(buffer.frameLength) { sum += ch[i] * ch[i] }
                let rms = sqrt(sum / Float(max(buffer.frameLength, 1)))
                let lvl = Double(min(1, rms * 12))
                Task { @MainActor in self?.level = lvl }
            }
            guard let converter else { cont.yield(AnalyzerInput(buffer: buffer)); return }
            let ratio = format.sampleRate / micFormat.sampleRate
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32) else { return }
            var fed = false
            var err: NSError?
            converter.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true; status.pointee = .haveData; return buffer
            }
            if err == nil, out.frameLength > 0 { cont.yield(AnalyzerInput(buffer: out)) }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// Stops listening and waits until the last words are recognised.
    func stop() async {
        guard state == .listening else { generation += 1; await teardown(); if case .preparing = state { state = .idle }; return }
        state = .finishing
        removeGuards()
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0); engine = nil
        input?.finish(); input = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await resultsTask?.value
        if !liveText.isEmpty { finalText = (finalText + " " + liveText).trimmingCharacters(in: .whitespaces); liveText = "" }
        analyzer = nil; resultsTask = nil; level = 0
        state = .idle
    }

    func cancel() async { generation += 1; await teardown(); state = .idle }

    private func teardown() async {
        removeGuards()
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0); engine = nil
        input?.finish(); input = nil
        await analyzer?.cancelAndFinishNow(); analyzer = nil
        resultsTask?.cancel(); resultsTask = nil
        level = 0
    }
}

enum DictationProbe {
    static func report() async {
        print("SpeechTranscriber.isAvailable:", SpeechTranscriber.isAvailable)
        let loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "de-DE"))
        print("Deutsch unterstützt:", loc?.identifier ?? "nein")
        print("Installiert:", await SpeechTranscriber.installedLocales.map(\.identifier).filter { $0.hasPrefix("de") })
        if let loc {
            let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            print("Status:", await AssetInventory.status(forModules: [t]))
            // Transcribe a spoken test file (made with `say`), never downloads anything here.
            if let path = CommandLine.arguments.drop(while: { $0 != "--dictation-test" }).dropFirst().first {
                let needs = (try? await AssetInventory.assetInstallationRequest(supporting: [t])) != nil
                guard !needs else { print("Sprachmodell nicht installiert – Test übersprungen"); return }
                do {
                    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
                    let analyzer = try await SpeechAnalyzer(inputAudioFile: file, modules: [t], finishAfterFile: true)
                    _ = analyzer
                    var out = ""
                    for try await r in t.results where r.isFinal { out += String(r.text.characters) + " " }
                    print("TEXT:", out.trimmingCharacters(in: .whitespaces))
                } catch { print("Fehler:", error) }
            }
        }
    }
}
