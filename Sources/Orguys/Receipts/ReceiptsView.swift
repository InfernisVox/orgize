import SwiftUI
import UniformTypeIdentifiers
import OrguysCore

/// „Belege“: receipts for the tax return, read on this Mac, sorted into categories, summed per year.
struct ReceiptsView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true
    @ViewState private var year: Int?
    @ViewState private var filter: Filter = .all
    @ViewState private var search = ""
    @ViewState private var reading = 0
    @ViewState private var message: String?
    @ViewState private var dropping = false
    @ViewState private var openID: UUID?

    enum Filter: Hashable { case all, open, category(TaxCategory) }

    var body: some View {
        if AppLock.shared.hidesReceipts(store.data) {
            LockedView(title: "Belege sind gesperrt", reason: "deine Belege zu zeigen")
                // An open receipt must not stay in memory behind the lock and reappear.
                .onAppear { openID = nil; search = "" }
        } else { content }
    }

    @ViewBuilder private var content: some View {
        let all = store.data.receipts
        let years = Array(Set(all.map(\.year))).sorted(by: >)
        let shownYear = year.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? Calendar.current.component(.year, from: Date())
        let ofYear = all.filter { $0.year == shownYear }
        let deductible = ofYear.filter { $0.category?.deductible == true }.compactMap(\.cents).reduce(0, +)
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: "Belege", subtitle: all.isEmpty ? "Kassenzettel für die Steuer" : "\(ofYear.count) Belege \(String(shownYear)) · \(Money.text(deductible)) € absetzbar") {
                    HStack(spacing: Theme.s) {
                        if !ofYear.isEmpty {
                            Button { export(ofYear, shownYear) } label: { Label("Exportieren", systemImage: "square.and.arrow.up") }
                                .buttonStyle(OutlineButtonStyle())
                                .help("Alle Belege \(String(shownYear)) als Ordner mit Tabelle (CSV), nach Kategorie sortiert")
                        }
                        if store.data.receiptsLocked {
                            Button { AppLock.shared.lock() } label: { Image(systemName: "lock.open") }.buttonStyle(IconButtonStyle())
                                .help("Jetzt sperren").accessibilityLabel("Jetzt sperren")
                        }
                        Button { pick() } label: { Label("Beleg hinzufügen", systemImage: "plus") }
                            .buttonStyle(PrimaryButtonStyle(height: 32))
                    }
                }
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle").font(.ui(13)).foregroundStyle(Theme.red)
                        .onTapGesture { self.message = nil }
                }
                if reading > 0 {
                    HStack(spacing: Theme.s) { LoadingSpinner(size: 14); Text("Beleg wird gelesen … (beim ersten Mal kann das ein, zwei Minuten dauern)").font(.ui(13)).foregroundStyle(Theme.mutedText) }
                }
                if all.isEmpty {
                    EmptyState(symbol: "doc.text.viewfinder", title: "Noch keine Belege",
                               text: "Zieh Fotos, Scans oder PDFs hierher. orguys liest Geschäft, Datum und Betrag direkt auf deinem Mac und schlägt eine Kategorie vor.") {
                        Button("Dateien auswählen") { pick() }.buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
                } else {
                    if years.count > 1 {
                        FlowLayout(spacing: 6) {
                            ForEach(years, id: \.self) { y in
                                Button(String(y)) { withAnimation(Theme.snappy) { year = y; filter = .all } }.buttonStyle(ChipStyle(on: y == shownYear))
                            }
                        }
                    }
                    summary(ofYear)
                    list(ofYear)
                }
            }
            .padding(.horizontal, Theme.page)
            .padding(.top, Theme.s)
            .padding(.bottom, 112)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.accent.opacity(0.06))
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(Theme.m).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in load(urls); return !urls.isEmpty } isTargeted: { dropping = $0 }
        .sheet(item: Binding(get: { openID.map(OpenReceipt.init) }, set: { openID = $0?.id })) { o in
            ReceiptSheet(id: o.id) { openID = nil }.environment(store).preferredColorScheme(.dark)
        }
    }

    private struct OpenReceipt: Identifiable { let id: UUID }

    // MARK: Categories with sums; a click filters the list

    private func summary(_ receipts: [Receipt]) -> some View {
        let groups = Dictionary(grouping: receipts.filter { $0.category != nil }, by: { $0.category! })
        let unsorted = receipts.filter { $0.category == nil }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: Theme.s)], alignment: .leading, spacing: Theme.s) {
            if !unsorted.isEmpty { tile("Noch zuordnen", "questionmark.circle", unsorted, .open, strong: true) }
            ForEach(TaxCategory.allCases.filter { groups[$0] != nil }) { c in
                tile(c.label, c.symbol, groups[c] ?? [], .category(c))
            }
        }
    }

    private func tile(_ title: String, _ symbol: String, _ xs: [Receipt], _ f: Filter, strong: Bool = false) -> some View {
        let on = filter == f
        return Button { withAnimation(Theme.snappy) { filter = on ? .all : f } } label: {
            HStack(spacing: Theme.m) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(strong || on ? Theme.accent : Theme.mutedText).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(13)).foregroundStyle(Theme.mutedText).lineLimit(1)
                    Text("\(Money.text(xs.compactMap(\.cents).reduce(0, +))) €").font(.ui(16, .semibold)).monospacedDigit()
                }
                Spacer(minLength: 0)
                Text("\(xs.count)").font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
            }
            .padding(Theme.m)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(on ? Theme.accent.opacity(0.1) : Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: List

    private func list(_ receipts: [Receipt]) -> some View {
        let q = search.trimmingCharacters(in: .whitespaces)
        let shown = receipts.filter { r in
            let fits = switch filter { case .all: true; case .open: r.category == nil; case .category(let c): r.category == c }
            return fits && (q.isEmpty || r.merchant.localizedCaseInsensitiveContains(q) || (r.note ?? "").localizedCaseInsensitiveContains(q))
        }.sorted { $0.date > $1.date }
        let months = Dictionary(grouping: shown) { Calendar.current.component(.month, from: $0.date) }.sorted { $0.key > $1.key }
        return VStack(alignment: .leading, spacing: Theme.l) {
            if receipts.count > 5 { SearchField(prompt: "Geschäft oder Notiz …", text: $search).frame(maxWidth: 320) }
            if shown.isEmpty { Text("Keine Belege gefunden.").font(.ui(14)).foregroundStyle(Theme.mutedText) }
            ForEach(months, id: \.key) { month, xs in
                VStack(alignment: .leading, spacing: Theme.s) {
                    SectionLabel(Calendar.current.standaloneMonthSymbols[month - 1])
                    VStack(spacing: 0) {
                        ForEach(Array(xs.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Rectangle().fill(Theme.border).frame(height: 1) }
                            ReceiptRow(receipt: r) { openID = r.id }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
                }
            }
        }
    }

    // MARK: Actions

    private func pick() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf, .image]
        p.allowsMultipleSelection = true
        p.prompt = "Hinzufügen"
        if p.runModal() == .OK { load(p.urls) }
    }

    private func load(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        message = nil
        reading += 1
        let before = Set(store.data.receipts.map(\.id))
        Task {
            let problem = await store.importReceipts(urls)
            reading -= 1
            message = problem
            let new = store.data.receipts.filter { !before.contains($0.id) }
            if let newest = new.max(by: { $0.date < $1.date }) { year = newest.year; filter = .all }
            if new.count == 1 { openID = new[0].id } // one receipt: check what was read right away
        }
    }

    private func export(_ receipts: [Receipt], _ year: Int) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.message = "Wohin soll der Ordner „Belege \(year)“?"
        p.prompt = "Hier sichern"
        guard p.runModal() == .OK, let dir = p.url else { return }
        do {
            NSWorkspace.shared.activateFileViewerSelecting([try AppStore.exportReceipts(receipts, year: year, to: dir)])
            message = nil
        } catch { message = "Export nicht vollständig: \(error.localizedDescription)" }
    }
}

struct ReceiptRow: View {
    @Environment(AppStore.self) private var store
    let receipt: Receipt
    let open: () -> Void
    @ViewState private var hover = false

    var body: some View {
        HStack(spacing: Theme.m) {
            Button(action: open) {
                HStack(spacing: Theme.m) {
                    ReceiptThumb(file: receipt.file, side: 40).frame(width: 34, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(receipt.merchant.isEmpty ? "Ohne Namen" : receipt.merchant).font(.ui(14, .medium)).lineLimit(1)
                        Text([receipt.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), receipt.note ?? ""]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                    }
                    Spacer(minLength: Theme.m)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            TaxCategoryMenu(category: receipt.category) { c in store.updateReceipt(receipt.id) { $0.category = c } }
            Text(receipt.cents.map { "\(Money.text($0)) €" } ?? "Betrag fehlt")
                .font(.ui(14, .semibold)).monospacedDigit()
                .foregroundStyle(receipt.cents == nil ? Theme.red : Theme.foreground)
                .frame(width: 104, alignment: .trailing)
        }
        .padding(.horizontal, Theme.m).padding(.vertical, 9)
        .background(hover ? Theme.fill.opacity(0.5) : .clear)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Öffnen") { open() }
            Button("Original im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([ReceiptFiles.url(receipt.file)]) }
            Divider()
            Button("Löschen", role: .destructive) { withAnimation(Theme.snappy) { store.deleteReceipt(receipt.id) } }
        }
    }
}

struct TaxCategoryMenu: View {
    let category: TaxCategory?
    let pick: (TaxCategory?) -> Void
    var body: some View {
        Menu {
            ForEach(TaxCategory.allCases) { c in Button { pick(c) } label: { Label(c.label, systemImage: c.symbol) } }
            Divider()
            Button("Noch offen") { pick(nil) }
        } label: {
            HStack(spacing: 6) {
                Text(category?.label ?? "Kategorie wählen").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.ui(12.5, .medium))
            .foregroundStyle(category == nil ? Theme.accent : Theme.foreground)
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(OutlineButtonStyle(height: 28)).fixedSize()
    }
}

struct ReceiptThumb: View {
    let file: String
    let side: CGFloat
    var fill = true
    @ViewState private var image: NSImage?
    var body: some View {
        ZStack {
            Theme.fill
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Image(systemName: "doc.text").font(.system(size: 14)).foregroundStyle(Theme.mutedText)
            }
        }
        .task(id: file) { image = await ReceiptFiles.preview(file, side: side) }
    }
}

/// The original on the left, what was read from it on the right, to check and correct.
struct ReceiptSheet: View {
    @Environment(AppStore.self) private var store
    let id: UUID
    let close: () -> Void
    @ViewState private var amount = ""
    @ViewState private var loaded = false

    var body: some View {
        if let r = store.data.receipts.first(where: { $0.id == id }) {
            HStack(spacing: 0) {
                Button { AttachmentFiles.open(ReceiptFiles.url(r.file)) } label: {
                    ReceiptThumb(file: r.file, side: 900, fill: false).frame(width: 360).frame(maxHeight: .infinity).clipped()
                }
                .buttonStyle(.plain).help("Original öffnen")
                Rectangle().fill(Theme.border).frame(width: 1)
                VStack(alignment: .leading, spacing: Theme.l) {
                    Text("Beleg prüfen").font(.ui(18, .semibold))
                    field("Geschäft") {
                        TextField("Name", text: Binding(get: { r.merchant }, set: { v in store.updateReceipt(id) { $0.merchant = v } }))
                            .textFieldStyle(.plain).fieldBox()
                    }
                    HStack(spacing: Theme.m) {
                        field("Betrag (€)") {
                            TextField("0,00", text: $amount).textFieldStyle(.plain).monospacedDigit().fieldBox()
                                .onChange(of: amount) { _, v in if loaded { store.updateReceipt(id) { $0.cents = Money.parse(v) } } }
                        }
                        field("Datum") {
                            DatePicker("", selection: Binding(get: { r.date }, set: { v in store.updateReceipt(id) { $0.date = v } }), displayedComponents: .date)
                                .labelsHidden().datePickerStyle(.field)
                        }
                    }
                    field("Kategorie") { TaxCategoryMenu(category: r.category) { c in store.updateReceipt(id) { $0.category = c } } }
                    field("Notiz") {
                        TextField("z. B. Monitor fürs Homeoffice", text: Binding(get: { r.note ?? "" }, set: { v in store.updateReceipt(id) { $0.note = v.isEmpty ? nil : v } }))
                            .textFieldStyle(.plain).fieldBox()
                    }
                    Spacer()
                    Text("Die Kategorien helfen beim Sortieren. Ob etwas absetzbar ist, entscheidet das Finanzamt.")
                        .font(.ui(12)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button { close(); store.deleteReceipt(id) } label: { Label("Löschen", systemImage: "trash") }
                            .buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.red)
                        Spacer()
                        Button("Fertig", action: close).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    }
                }
                .padding(Theme.xl)
                .frame(width: 380)
            }
            .font(.ui(14)).foregroundStyle(Theme.foreground).tint(Theme.accent)
            .frame(height: 520)
            .background(Theme.surface)
            .onAppear {
                amount = r.cents.map { Money.text($0, grouping: false) } ?? ""
                DispatchQueue.main.async { loaded = true }
            }
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(label).font(.ui(12.5, .medium)).foregroundStyle(Theme.mutedText); content() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
