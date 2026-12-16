import SwiftUI
import OrgizeCore

/// Bring-style shopping list: tiles grouped by category, tap to tick off.
struct ShoppingView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true
    @ViewState private var input = ""
    @FocusState private var inputFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 120), spacing: 8)]

    var body: some View {
        let open = store.data.shopping.filter { !$0.done }
        let bought = store.data.shopping.filter(\.done).sorted { $0.createdAt > $1.createdAt }
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: 22) {
                addField
                if open.isEmpty {
                    VStack(spacing: 6) {
                        Text("🛒").font(.system(size: 40))
                        Text("Alles erledigt").font(.system(size: 14, weight: .semibold))
                        Text("Produkte aus Notizen landen hier mit einem Klick.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
                ForEach(ShopGroup.allCases) { group in
                    let cats = Catalog.categories.filter { $0.group == group }
                    let items = open.filter { item in cats.contains { $0.id == item.categoryID } }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.rawValue).font(.system(size: 15, weight: .semibold))
                            ForEach(cats) { cat in
                                let catItems = items.filter { $0.categoryID == cat.id }
                                if !catItems.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("\(cat.emoji) \(cat.name)").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                                        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                                            ForEach(catItems) { ShoppingTile(item: $0) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if !bought.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Zuletzt gekauft").font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Button("Leeren") { store.clearBoughtShopping() }
                                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                            ForEach(bought.prefix(24)) { ShoppingTile(item: $0) }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .animation(.spring(duration: 0.3), value: store.data.shopping)
    }

    private var addField: some View {
        let guess = Catalog.guess(input)
        let matches = input.count >= 2
            ? Catalog.products.filter { p in p.name.lowercased().hasPrefix(input.lowercased()) || p.keywords.contains { $0.hasPrefix(input.lowercased()) } }.prefix(5)
            : []
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(input.isEmpty ? "➕" : guess.emoji).font(.system(size: 18))
                TextField("Was brauchst du?", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($inputFocused)
                    .onSubmit { store.addShopping(input); input = "" }
                if !input.isEmpty {
                    Text(Catalog.category(guess.categories.first ?? "sonstiges").name)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .cardStyle(radius: 12)
            if !matches.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(matches), id: \.name) { p in
                        Button("\(p.emoji) \(p.name)") { store.addShopping(p.name, emoji: p.emoji); input = "" }
                            .buttonStyle(ChipStyle(on: false))
                    }
                }
            }
        }
    }
}

struct ShoppingTile: View {
    @Environment(AppStore.self) private var store
    let item: ShoppingItem
    @ViewState private var hover = false

    var body: some View {
        let tint = item.done ? Color.gray : Color(hex: "#E5484D")
        Button { store.toggleShopping(item.id) } label: {
            VStack(spacing: 5) {
                Text(item.emoji).font(.system(size: 28))
                    .grayscale(item.done ? 1 : 0)
                Text(item.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(item.done ? Color.secondary : Color.white)
            .frame(maxWidth: .infinity, minHeight: 86)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(item.done ? 0.15 : 0.9)))
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(item.done ? "Wieder auf die Liste" : "Abhaken")
        .contextMenu {
            Menu("Kategorie") {
                ForEach(Catalog.categories) { c in
                    Button("\(c.emoji) \(c.name)") { store.setShoppingCategory(item.id, c.id) }
                }
            }
            if let n = item.noteID, store.note(n) != nil {
                Button("Notiz öffnen") { store.openNoteID = n; store.section = .notes }
            }
            Button("Entfernen", role: .destructive) { store.removeShopping(item.id) }
        }
    }
}
