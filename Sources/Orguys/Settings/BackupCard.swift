import AppKit
import SwiftUI
import UniformTypeIdentifiers
import OrguysCore

struct BackupCard: View {
    @Environment(AppStore.self) private var store
    @ViewState private var entries: [Backups.Entry] = []
    @ViewState private var message: String?
    @ViewState private var restoring: (label: String, data: AppData)?
    @ViewState private var asking: Asking?
    @ViewState private var busy = false
    @ViewState private var confirmOff = false
    @ViewState private var confirmOld = false

    enum Asking: Identifiable {
        case new(thenExport: Bool), open(URL, String)
        var id: String { switch self { case .new: "new"; case .open(let u, _): u.path } }
    }
    static let type = UTType(filenameExtension: BackupFile.fileExtension) ?? .data

    var body: some View {
        let on = store.data.backup.encrypted
        let plain = entries.filter { !$0.isEncrypted }
        SettingsCard(title: "Backups", subtitle: "Eine Kopie vom letzten Start gibt es immer. Zusätzliche Stände legt orguys im gewählten Abstand an.") {
            if let p = message ?? BackupService.shared.problem {
                HStack(spacing: Theme.s) {
                    if busy { LoadingSpinner(size: 14) }
                    Text(p).font(.ui(13)).foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Theme.s)
            }
            SettingRow(title: "Automatisch sichern", detail: entries.first.map { "Letztes Backup: \($0.date.formatted(date: .abbreviated, time: .shortened))" } ?? "Noch kein Backup.") {
                Picker("Abstand", selection: Binding(get: { store.data.backup.interval }, set: { v in store.mutate { $0.backup.interval = v }; BackupService.shared.check(store); reload(after: 1) })) {
                    ForEach(BackupInterval.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if store.data.backup.interval != .off {
                SettingRow(title: "Aufheben", detail: "Ältere Stände werden gelöscht.") {
                    Picker("Anzahl", selection: Binding(get: { store.data.backup.keep }, set: { v in store.mutate { $0.backup.keep = v } })) {
                        ForEach([5, 14, 30, 60], id: \.self) { Text("\($0) Stände").tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            SettingRow(title: "Backups verschlüsseln",
                       detail: on ? "Neue Stände öffnen sich nur mit deinem Passwort. Auf diesem Mac merkt sich der Schlüsselbund den Schlüssel."
                                  : "Schützt die Stände, wenn du sie auf eine Festplatte oder in eine Cloud kopierst.") {
                HStack(spacing: Theme.s) {
                    if on { Button("Passwort ändern …") { asking = .new(thenExport: false) }.buttonStyle(OutlineButtonStyle()) }
                    Toggle("", isOn: Binding(get: { on }, set: { if $0 { asking = .new(thenExport: false) } else { confirmOff = true } }))
                        .toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Backups verschlüsseln")
                }
            }
            if on, !plain.isEmpty {
                SettingRow(title: plain.count == 1 ? "1 älterer Stand ist offen lesbar" : "\(plain.count) ältere Stände sind offen lesbar", detail: "orguys legt verschlüsselte Fassungen an, prüft sie und verschiebt die offenen in den Papierkorb.") {
                    Button("Verschlüsseln …") { confirmOld = true }.buttonStyle(OutlineButtonStyle())
                }
            }
            SettingRow(title: "Backups", detail: "Aufgaben, Notizen, Rezepte und Einstellungen, ohne Fotos und Belege.") {
                HStack(spacing: Theme.s) {
                    Menu("Wiederherstellen") {
                        ForEach(entries.prefix(30)) { e in
                            Button { ask(e.url, label(e)) } label: { Label(label(e), systemImage: e.isEncrypted ? "lock" : "doc") }
                        }
                    }
                    .menuStyle(.button).buttonStyle(OutlineButtonStyle()).fixedSize().disabled(entries.isEmpty)
                    Button("Jetzt sichern") { run("Sichere …") { try await BackupService.shared.make(store, keep: 0); return "Gesichert." } }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
            SettingRow(title: "Alles exportieren", detail: "Eine Datei mit Daten, Rezeptfotos, Belegen und Anhängen, zum Beispiel für einen neuen Mac.") {
                HStack(spacing: Theme.s) {
                    Menu("Exportieren") {
                        Button("Mit Passwort geschützt …") { if BackupVault.key == nil || !on { asking = .new(thenExport: true) } else { export(encrypted: true) } }
                        Button("Offen als .zip …") { export(encrypted: false) }
                    }
                    .menuStyle(.button).buttonStyle(OutlineButtonStyle()).fixedSize()
                    Button("Importieren …") { importFile() }.buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .disabled(busy)
        .onAppear { reload() }
        .sheet(item: $asking) { a in
            Group {
                switch a {
                case .new(let export):
                    NewPasswordSheet(title: export ? "Passwort für diese Datei" : on ? "Neues Passwort für Backups" : "Passwort für Backups") { k in
                        try BackupVault.save(k)
                        // A password for one export does not change how the backups are written.
                        if export { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.export(encrypted: true) }; return }
                        store.mutate { $0.backup.encrypted = true }
                        message = on ? "Neues Passwort gesetzt. Ältere Stände öffnen sich weiter mit dem alten." : "Backups werden ab jetzt verschlüsselt."
                    } close: { asking = nil }
                case .open(let url, let label):
                    OpenPasswordSheet(label: label) { pw in
                        if case .data(let d) = try await BackupVault.open(url, password: pw) {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { restoring = (label, d) }
                        }
                    } close: { asking = nil }
                }
            }
            .preferredColorScheme(.dark)
        }
        .alert("Daten ersetzen?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } })) {
            Button("Ersetzen", role: .destructive) {
                guard let r = restoring else { return }
                restoring = nil
                run("Sichere den jetzigen Stand …") {
                    do { try await BackupService.shared.make(store, keep: 0) } catch { return "Nicht geladen, weil der jetzige Stand nicht gesichert werden konnte: \(error.localizedDescription)" }
                    store.replaceAll(with: r.data)
                    return "Geladen: \(r.label). Der Stand davor liegt unter Backups."
                }
            }
            Button("Abbrechen", role: .cancel) { restoring = nil }
        } message: { Text("Alles in orguys wird durch „\(restoring?.label ?? "")“ ersetzt. Der jetzige Stand wird vorher gesichert.") }
        .confirmationDialog("Backups nicht mehr verschlüsseln?", isPresented: $confirmOff) {
            Button("Ausschalten", role: .destructive) { store.mutate { $0.backup.encrypted = false }; message = "Neue Backups sind wieder offen lesbar." }
        } message: { Text("Neue Stände kann dann jeder lesen, der an die Dateien kommt. Vorhandene verschlüsselte Stände bleiben verschlüsselt.") }
        .confirmationDialog("Ältere Stände verschlüsseln?", isPresented: $confirmOld) {
            Button("Verschlüsseln") {
                run("Verschlüssele …") {
                    guard let k = BackupVault.key else { throw BackupFile.Failure.noKey }
                    let n = try await BackupVault.encryptOld(plain, key: k)
                    return "\(n) \(n == 1 ? "Stand" : "Stände") verschlüsselt. Die offenen Fassungen liegen im Papierkorb, bis du ihn leerst."
                }
            }
        } message: { Text("Die offenen Fassungen wandern danach in den Papierkorb.") }
    }

    private func label(_ e: Backups.Entry) -> String { e.date.formatted(date: .abbreviated, time: .shortened) }
    private func reload(after s: Double = 0) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { entries = Backups.list() } }
    private func run(_ doing: String, _ work: @escaping @MainActor () async throws -> String?) {
        busy = true; message = doing
        Task {
            do { message = try await work() } catch { message = error.localizedDescription }
            busy = false; entries = Backups.list()
        }
    }
    private func ask(_ url: URL, _ label: String) {
        run("Lese \(label) …") {
            switch try await BackupVault.open(url) {
            case .data(let d): restoring = (label, d)
            case .needsPassword: asking = .open(url, label)
            }
            return nil
        }
    }
    private func export(encrypted: Bool) {
        Task {
            if AppLock.isUsed(store.data) { guard await AppLock.shared.unlock("gesperrte Notizen und Belege mit zu exportieren") else { return } }
            let p = NSSavePanel()
            p.allowedContentTypes = [encrypted ? Self.type : .zip]
            p.nameFieldStringValue = "orguys \(Date().formatted(.iso8601.year().month().day())).\(encrypted ? BackupFile.fileExtension : "zip")"
            guard p.runModal() == .OK, let u = p.url else { return }
            run("Exportiere …") {
                let key = encrypted ? BackupVault.key : nil
                if encrypted, key == nil { throw BackupFile.Failure.noKey }
                try await BackupVault.export(store.data, to: u, key: key)
                return "Exportiert: \(u.lastPathComponent)"
            }
        }
    }
    private func importFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.zip, .json, Self.type]
        if p.runModal() == .OK, let u = p.url { ask(u, u.lastPathComponent) }
    }
}

struct NewPasswordSheet: View {
    let title: String
    let done: (BackupKey) throws -> Void
    let close: () -> Void
    @ViewState private var first = ""
    @ViewState private var second = ""
    @ViewState private var error: String?
    @ViewState private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        let ok = first.count >= BackupKey.minPassword && first == second
        VStack(alignment: .leading, spacing: Theme.l) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ui(18, .semibold))
                Text("orguys speichert das Passwort nicht. Vergisst du es, kommt auf einem anderen Mac niemand mehr an die verschlüsselten Dateien. Leg es am besten in deinen Passwortmanager.")
                    .font(.ui(13.5)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
            SecureField("Mindestens \(BackupKey.minPassword) Zeichen", text: $first).textFieldStyle(.plain).fieldBox().focused($focused)
            SecureField("Noch einmal", text: $second).textFieldStyle(.plain).fieldBox().onSubmit { if ok { go() } }
            if let e = error ?? (!second.isEmpty && first != second && second.count >= first.count ? "Die beiden Eingaben sind verschieden." : nil) {
                Text(e).font(.ui(13)).foregroundStyle(Theme.red)
            }
            HStack {
                if busy { LoadingSpinner(size: 14) }
                Spacer()
                Button("Abbrechen", action: close).buttonStyle(GhostButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Verschlüsseln", action: go).buttonStyle(PrimaryButtonStyle()).disabled(!ok || busy).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.xl).frame(width: 440).background(Theme.surface)
        .font(.ui(14)).foregroundStyle(Theme.foreground).tint(Theme.accent)
        .onAppear { focused = true }
    }
    private func go() {
        busy = true; error = nil
        let pw = first
        Task {
            do {
                try done(try await Task.detached(priority: .userInitiated) { try BackupKey(password: pw) }.value)
                close()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct OpenPasswordSheet: View {
    let label: String
    let done: (String) async throws -> Void
    let close: () -> Void
    @ViewState private var password = ""
    @ViewState private var error: String?
    @ViewState private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Backup öffnen").font(.ui(18, .semibold))
                Text("„\(label)“ wurde mit einem anderen Passwort verschlüsselt, als dieser Mac gerade benutzt.").font(.ui(13.5)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
            SecureField("Passwort des Backups", text: $password).textFieldStyle(.plain).fieldBox().focused($focused).onSubmit(go)
            if let error { Text(error).font(.ui(13)).foregroundStyle(Theme.red) }
            HStack {
                if busy { LoadingSpinner(size: 14) }
                Spacer()
                Button("Abbrechen", action: close).buttonStyle(GhostButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Öffnen", action: go).buttonStyle(PrimaryButtonStyle()).disabled(password.isEmpty || busy).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.xl).frame(width: 440).background(Theme.surface)
        .font(.ui(14)).foregroundStyle(Theme.foreground).tint(Theme.accent)
        .onAppear { focused = true }
    }
    private func go() {
        guard !password.isEmpty, !busy else { return }
        busy = true; error = nil
        Task {
            do { try await done(password); close() } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
