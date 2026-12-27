import SwiftUI
import Translation
import OrguysCore

/// The „Gemeinsam kochen“ strip above the steps in the cook view.
struct CookTogetherBar: View {
    @Environment(AppStore.self) private var store
    @Environment(CookShareSession.self) private var share
    let recipe: Recipe
    let servings: Int
    @ViewState private var copied = false
    /// Also send an English version (translated on this Mac before the link exists); each friend picks the language.
    @AppStorage("share.english") private var english = false
    @ViewState private var translation: TranslationSession.Configuration?
    @ViewState private var translating = false
    @ViewState private var translateError: String?

    var body: some View {
        let configured = store.data.share.server != nil
        VStack(alignment: .leading, spacing: Theme.m) {
            // In a narrow column the buttons go below the text instead of squeezing it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Theme.m) {
                    icon
                    words(configured: configured).frame(minWidth: 220, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
                    controls(configured: configured).fixedSize()
                }
                HStack(alignment: .top, spacing: Theme.m) {
                    icon
                    VStack(alignment: .leading, spacing: Theme.s) {
                        words(configured: configured)
                        controls(configured: configured)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if sharingHere, let pin = share.pin {
                Rectangle().fill(Theme.green.opacity(0.25)).frame(height: 1)
                pinRow(pin)
            }
        }
        .padding(.horizontal, Theme.l).padding(.vertical, Theme.m)
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius + 2).fill(sharingHere ? Theme.green.opacity(0.07) : Theme.fill.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius + 2).strokeBorder(sharingHere ? Theme.green.opacity(0.35) : Theme.border))
        .animation(Theme.snappy, value: share.status)
        .animation(Theme.snappy, value: share.people)
        .translationTask(translation) { session in
            let shared = CookShareSession.shared(recipe)
            let texts = shared.translatableTexts
            do {
                var table: [String: String] = [:]
                let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: "\($0.offset)") }
                for r in try await session.translations(from: requests) {
                    if let k = r.clientIdentifier.flatMap(Int.init), k < texts.count { table[texts[k]] = r.targetText }
                }
                translating = false
                await share.start(recipe: recipe, servings: servings, shared: shared.withEnglish(table))
                if share.isSharing(recipe.id) { flashCopied() }
            } catch {
                translating = false
                translateError = "Übersetzen hat nicht geklappt (\(error.localizedDescription)). Ohne „Auch auf Englisch“ geht es nur auf Deutsch."
            }
            translation = nil
        }
    }

    private func words(configured: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.ui(14, .medium))
            Text(detail(configured: configured)).font(.ui(13)).foregroundStyle(Theme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func startSharing() {
        translateError = nil
        guard english else {
            Task { await share.start(recipe: recipe, servings: servings); if share.isSharing(recipe.id) { flashCopied() } }
            return
        }
        // Apple Translation on this Mac; macOS asks once to download English if needed. Nothing leaves the Mac.
        translating = true
        translation = TranslationSession.Configuration(source: Locale.Language(identifier: "de"), target: Locale.Language(identifier: "en"))
    }

    private var sharingHere: Bool { share.isSharing(recipe.id) }
    private var otherRecipe: Recipe? {
        guard share.isRunning, let id = share.recipeID, id != recipe.id else { return nil }
        return store.recipe(id)
    }

    @ViewBuilder private var icon: some View {
        if sharingHere && share.status == .live {
            Circle().fill(Theme.green).frame(width: 8, height: 8)
                .overlay(Circle().stroke(Theme.green.opacity(0.35), lineWidth: 4))
                .frame(width: 22)
        } else if translating || share.status == .starting || (sharingHere && share.status == .reconnecting) {
            LoadingSpinner(size: 16).frame(width: 22)
        } else {
            Image(systemName: "person.2.wave.2").font(.system(size: 15)).foregroundStyle(Theme.accent).frame(width: 22)
        }
    }

    private var title: String {
        if sharingHere {
            let lang = share.hasEnglish ? " · DE/EN" : ""
            return share.status == .reconnecting ? "Gemeinsam kochen · verbinde neu …" : "Gemeinsam kochen · live\(lang)"
        }
        if translating { return "Gemeinsam kochen · übersetze ins Englische …" }
        if case .failed = share.status { return "Teilen hat nicht geklappt" }
        if share.status == .ended { return "Koch-Sitzung beendet" }
        return "Gemeinsam kochen"
    }

    private func detail(configured: Bool) -> String {
        if sharingHere {
            let who = share.people.isEmpty ? "Noch niemand hat etwas abgehakt." : "Dabei: \(share.people.map { "\(ShareAvatar.emoji(for: $0)) \($0)" }.joined(separator: "  "))"
            return copied ? "Link kopiert, schick ihn per Nachricht. \(who)" : who
        }
        if let other = otherRecipe { return "Läuft gerade für „\(other.title)“." }
        if let translateError { return translateError }
        if case .failed(let msg) = share.status { return msg }
        if share.status == .ended { return "Der Link funktioniert nicht mehr." }
        if !configured { return "Einmal einrichten, dann bekommen Freunde einen Link und haken im Browser mit." }
        if !store.data.network.cookShare { return "Dafür braucht orguys Internet, nur zu deinem eigenen Vercel-Projekt und nur während der Sitzung. Bisher ist es nicht erlaubt." }
        if english { return "Link und 6-stelliges Passwort für Freunde: Sie sehen Zutaten und Schritte, jeder wählt selbst Deutsch oder Englisch (auf diesem Mac übersetzt), und haken live mit. Ende-zu-Ende verschlüsselt." }
        return "Link und 6-stelliges Passwort für Freunde: Sie sehen Zutaten und Schritte und haken live mit. Ende-zu-Ende verschlüsselt."
    }

    @ViewBuilder private func controls(configured: Bool) -> some View {
        HStack(spacing: Theme.s) {
            if sharingHere {
                Button { share.copyLink(); flashCopied() } label: { Label("Link kopieren", systemImage: "link") }
                    .buttonStyle(OutlineButtonStyle())
                Button { Task { await share.end() } } label: { Text("Beenden") }
                    .buttonStyle(OutlineButtonStyle())
            } else if otherRecipe != nil {
                Button { Task { await share.end() } } label: { Text("Dort beenden") }.buttonStyle(OutlineButtonStyle())
            } else if !configured {
                Button("Einrichten") {
                    store.settingsTab = .share
                    withAnimation(Theme.snappy) { store.section = .settings }
                }
                .buttonStyle(OutlineButtonStyle())
            } else if !store.data.network.cookShare {
                Button { store.setNetwork(.cookShare, true) } label: { Label("Internet erlauben", systemImage: "network") }
                    .buttonStyle(OutlineButtonStyle())
                    .help(NetworkFeature.cookShare.detail)
            } else {
                Toggle("Auch auf Englisch", isOn: $english)
                    .toggleStyle(.checkbox).font(.ui(13))
                    .help("Schickt Titel, Zutaten und Schritte zusätzlich auf Englisch mit, auf diesem Mac mit Apple Übersetzen übersetzt. Auf der Seite kann jeder selbst zwischen Deutsch und Englisch wechseln. Dein Rezept in orguys bleibt deutsch.")
                    .disabled(translating || share.status == .starting)
                Button(action: startSharing) { Label("Link erstellen", systemImage: "link.badge.plus") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(translating || share.status == .starting)
            }
        }
        .fixedSize()
    }

    /// The password friends type in after opening the link, with how long it still works.
    private func pinRow(_ pin: String) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = max(0, (share.pinExpires ?? ctx.date).timeIntervalSince(ctx.date))
            HStack(alignment: .center, spacing: Theme.m) {
                Image(systemName: "key.fill").font(.system(size: 13)).foregroundStyle(left > 0 ? Theme.green : Theme.mutedText)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CookShareCrypto.formatPIN(pin))
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(left > 0 ? Theme.foreground : Theme.mutedText)
                        .strikethrough(left == 0)
                        .textSelection(.enabled)
                    Text(left > 0
                         ? "Passwort zum Öffnen · gilt noch \(Self.remaining(left)). Am besten getrennt vom Link sagen."
                         : "Passwort abgelaufen. Wer schon drin ist, bleibt dabei. Für Nachzügler ein neues erstellen.")
                        .font(.ui(12)).foregroundStyle(Theme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.m)
                HStack(spacing: Theme.s) {
                    if left > 0 {
                        Button { share.copyPIN(); flashPIN() } label: { Text(pinCopied ? "Kopiert" : "Kopieren") }
                            .buttonStyle(OutlineButtonStyle())
                    }
                    if left > 0 {
                        Button { Task { await share.renewPIN() } } label: { Label("Neues Passwort", systemImage: "arrow.clockwise") }
                            .buttonStyle(OutlineButtonStyle())
                    } else {
                        Button { Task { await share.renewPIN() } } label: { Label("Neues Passwort", systemImage: "arrow.clockwise") }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .fixedSize()
            }
        }
    }

    static func remaining(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 60 ? "\(Int((Double(s) / 60).rounded(.up))) min" : "\(s) s"
    }

    @ViewState private var pinCopied = false
    private func flashPIN() {
        pinCopied = true
        Task { try? await Task.sleep(for: .seconds(3)); pinCopied = false }
    }

    private func flashCopied() {
        copied = true
        Task { try? await Task.sleep(for: .seconds(4)); copied = false }
    }
}

/// Settings → Gemeinsam kochen.
struct CookShareSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(CookShareSession.self) private var share
    @ViewState private var address = ""
    @ViewState private var name = ""
    @ViewState private var checking = false
    @ViewState private var checkResult: String?
    @ViewState private var checkOK = false
    @ViewState private var secretCopied = false

    var body: some View {
        let s = store.data.share
        VStack(alignment: .leading, spacing: Theme.gutter) {
            SettingsCard(title: "Dein Teil-Dienst",
                         subtitle: "Ein kleines eigenes Vercel-Projekt (orgize-share) reicht die verschlüsselten Haken zwischen dir und deinen Freunden weiter.") {
                VStack(alignment: .leading, spacing: Theme.s) {
                    Text("Adresse").font(.ui(14, .medium))
                    HStack(spacing: Theme.s) {
                        TextField("https://orgize-share.vercel.app", text: $address).fieldBox()
                            .onSubmit(saveAddress)
                            .onChange(of: address) { saveAddress(rewrite: false) }
                        if s.server != nil && ShareSettings.normalizedServer(address) != nil {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).help("Gespeichert")
                        }
                    }
                    if !address.isEmpty && ShareSettings.normalizedServer(address) == nil {
                        Text("Bitte eine HTTPS-Adresse ohne Pfad, z. B. orgize-share.vercel.app.")
                            .font(.ui(12)).foregroundStyle(Theme.red)
                    }
                }
                .padding(.vertical, Theme.m)
                SettingRow(title: "Geheimer Schlüssel für Vercel",
                           detail: "In Vercel unter Settings → Environment Variables als ORGIZE_SHARE_SECRET eintragen. Damit kann nur dein orguys Sitzungen starten und beenden. Liegt im Schlüsselbund.") {
                    HStack(spacing: Theme.s) {
                        Button(secretCopied ? "Kopiert" : "Kopieren") {
                            SecretClipboard.copy(ShareHTTP.ownerSecret, clearAfter: 120)
                            secretCopied = true
                            Task { try? await Task.sleep(for: .seconds(3)); secretCopied = false }
                        }
                        .buttonStyle(OutlineButtonStyle())
                        Menu {
                            Button("Neuen Schlüssel erzeugen") { ShareHTTP.renewOwnerSecret(); checkResult = nil }
                        } label: { Image(systemName: "ellipsis") }
                            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(GhostButtonStyle()).fixedSize()
                    }
                }
                SettingRow(title: "Verbindung prüfen",
                           detail: checkResult ?? "Prüft Adresse, Speicher und Schlüssel, ohne etwas anzulegen.") {
                    HStack(spacing: Theme.s) {
                        if checking { LoadingSpinner(size: 16) }
                        if checkResult != nil && !checking {
                            Badge(text: checkOK ? "Bereit" : "Fehler", style: .soft(checkOK ? Theme.green : Theme.red))
                        }
                        Button("Prüfen") { runCheck() }.buttonStyle(OutlineButtonStyle())
                            .disabled(checking || ShareSettings.normalizedServer(address) == nil)
                    }
                }
                SettingRow(title: "Dein Name beim Abhaken", detail: "Freunde sehen ihn als Stempel auf deinen Schritten. Leer = jedes Mal ein zufälliger Tiername.") {
                    TextField("zufällig, z. B. Flinker Fuchs", text: $name).fieldBox().frame(width: 180)
                        .onSubmit { store.updateShare { $0.displayName = String(name.prefix(40)) } }
                        .onChange(of: name) { _, v in store.updateShare { $0.displayName = String(v.prefix(40)) } }
                }
            }

            SettingsCard(title: "Einmal einrichten", faq: true) {
                step(1, "Repo in Vercel importieren", "github.com/InfernisVox/orgize-share als neues Projekt hinzufügen. Keine Build-Einstellungen nötig.")
                step(2, "Speicher verbinden", "Im Projekt unter Storage „Upstash Redis“ (Marketplace, Gratis-Tarif) anlegen und verbinden. Die Zugangsdaten setzt Vercel selbst.")
                step(3, "Schlüssel eintragen", "Oben „Kopieren“ und in Vercel als Umgebungsvariable ORGIZE_SHARE_SECRET speichern, dann neu deployen.")
                step(4, "Adresse eintragen und prüfen", "Die Adresse des Projekts oben einfügen, „Prüfen“ klicken. Danach im Rezept „Link erstellen“.")
            }

            SettingsCard(title: "Datenschutz", faq: true) {
                point("lock", "Ende-zu-Ende verschlüsselt",
                      "Rezept und Haken werden auf deinem Mac bzw. im Browser mit AES-256-GCM verschlüsselt. Der Schlüssel steht nur im Link hinter dem #, den Browser nie an Server schicken.")
                point("key", "Zusätzlich ein Passwort",
                      "Jede Sitzung bekommt ein zufälliges 6-stelliges Passwort, das 30 Minuten gilt. Ohne es liefert der Server nichts aus, auch nicht verschlüsselt. Nach 10 falschen Versuchen ist es gesperrt; „Neues Passwort“ lässt Nachzügler rein.")
                point("server.rack", "Der Server sieht nur Datensalat",
                      "Vercel und Upstash speichern verschlüsselte Einträge und Zeitstempel und sehen wie jeder Webserver die IP-Adressen. Nach 24 Stunden oder „Beenden“ wird alles gelöscht.")
                point("square.and.arrow.up", "Nur was zum Kochen nötig ist",
                      "Titel, Zutaten, Schritte, Portionen, Haken, der Link zum Originalrezept und der Name, den jemand selbst eingibt. Kein Foto, keine anderen Daten aus orguys.")
                point("network", "Verbindung nur während einer Sitzung",
                      "orguys spricht nur mit der Adresse oben, nur per HTTPS, ohne Weiterleitungen, Cookies oder Cache. Beim Beenden von orguys wird eine laufende Sitzung mit beendet.")
                point("doc.on.clipboard", "Schlüssel und Passwort in der Zwischenablage",
                      "Als vertraulich markiert, damit Verlaufs-Apps sie nicht speichern, und nach 2 Minuten wieder gelöscht.")
            }
        }
        .onAppear { address = s.serverURL; name = s.displayName }
    }

    /// Saves as soon as the text is a valid address (no separate „Sichern“ needed).
    private func saveAddress() { saveAddress(rewrite: true) }
    private func saveAddress(rewrite: Bool) {
        let normalized = ShareSettings.normalizedServer(address)
        guard normalized != nil || address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let text = normalized?.absoluteString ?? ""
        if store.data.share.serverURL != text {
            store.updateShare { $0.serverURL = text }
            checkResult = nil
        }
        if rewrite { address = text }
    }

    private func runCheck() {
        saveAddress()
        guard let server = store.data.share.server else { return }
        checking = true
        Task {
            let r = await ShareHTTP.check(server: server)
            checkOK = r.ok
            checkResult = r.message
            checking = false
        }
    }

    private func step(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Text("\(n)").font(.ui(12, .semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                .frame(width: 22, height: 22).background(Circle().fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(14, .medium))
                Text(text).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.m)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(Theme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(14, .medium))
                Text(text).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.m)
    }
}
