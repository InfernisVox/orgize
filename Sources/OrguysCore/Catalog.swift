import Foundation

/// Bring!-style shopping categories and a small offline product dictionary (German).
public enum ShopGroup: String, CaseIterable, Identifiable, Sendable {
    case food = "Lebensmittel"
    case household = "Haushalt & Drogerie"
    case diy = "DIY & Garten"
    case tech = "Technik & Büro"
    case other = "Sonstiges"
    public var id: String { rawValue }
}

public struct ShopCategory: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let emoji: String
    public let group: ShopGroup
}

public struct CatalogProduct: Sendable {
    public let name: String
    public let emoji: String
    /// Best category first; at most two are offered as suggestions.
    public let categories: [String]
    public let keywords: [String]
}

public enum Catalog {
    public static let categories: [ShopCategory] = [
        .init(id: "obst", name: "Obst & Gemüse", emoji: "🥦", group: .food),
        .init(id: "brot", name: "Brot & Backwaren", emoji: "🥖", group: .food),
        .init(id: "milch", name: "Milch & Käse", emoji: "🧀", group: .food),
        .init(id: "fleisch", name: "Fleisch & Fisch", emoji: "🥩", group: .food),
        .init(id: "vorrat", name: "Vorrat & Konserven", emoji: "🥫", group: .food),
        .init(id: "getraenke", name: "Getränke", emoji: "🧃", group: .food),
        .init(id: "snacks", name: "Süßes & Snacks", emoji: "🍫", group: .food),
        .init(id: "tk", name: "Tiefkühl", emoji: "🧊", group: .food),
        .init(id: "drogerie", name: "Drogerie & Pflege", emoji: "🧴", group: .household),
        .init(id: "haushalt", name: "Haushalt & Putzen", emoji: "🧽", group: .household),
        .init(id: "apotheke", name: "Apotheke", emoji: "💊", group: .household),
        .init(id: "tier", name: "Tierbedarf", emoji: "🐾", group: .household),
        .init(id: "diy", name: "Baumarkt & DIY", emoji: "🔨", group: .diy),
        .init(id: "garten", name: "Garten & Pflanzen", emoji: "🌱", group: .diy),
        .init(id: "technik", name: "Technik & Elektronik", emoji: "🔌", group: .tech),
        .init(id: "buero", name: "Büro & Schreibwaren", emoji: "✏️", group: .tech),
        .init(id: "kleidung", name: "Kleidung", emoji: "👕", group: .other),
        .init(id: "sonstiges", name: "Sonstiges", emoji: "🛒", group: .other),
    ]

    public static func category(_ id: String) -> ShopCategory {
        categories.first { $0.id == id } ?? categories.last!
    }

    private static func p(_ name: String, _ emoji: String, _ cats: [String], _ keywords: String) -> CatalogProduct {
        CatalogProduct(name: name, emoji: emoji, categories: cats,
                       keywords: keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    }

    public static let products: [CatalogProduct] = [
        // Obst & Gemüse
        p("Äpfel", "🍎", ["obst"], "apfel, äpfel"), p("Bananen", "🍌", ["obst"], "banane, bananen"),
        p("Tomaten", "🍅", ["obst"], "tomate, tomaten"), p("Gurke", "🥒", ["obst"], "gurke, gurken"),
        p("Kartoffeln", "🥔", ["obst"], "kartoffel, kartoffeln"), p("Zwiebeln", "🧅", ["obst"], "zwiebel, zwiebeln"),
        p("Knoblauch", "🧄", ["obst"], "knoblauch"), p("Karotten", "🥕", ["obst"], "karotte, karotten, möhre, möhren"),
        p("Salat", "🥬", ["obst"], "salat, rucola, spinat"), p("Paprika", "🫑", ["obst"], "paprika"),
        p("Zitronen", "🍋", ["obst"], "zitrone, zitronen, limette, limetten"), p("Avocado", "🥑", ["obst"], "avocado, avocados"),
        p("Beeren", "🍓", ["obst"], "erdbeeren, himbeeren, heidelbeeren, beeren, trauben"),
        p("Brokkoli", "🥦", ["obst"], "brokkoli, zucchini, aubergine, pilze, champignons, ingwer, kräuter, basilikum"),
        // Brot
        p("Brot", "🍞", ["brot"], "brot, toast, toastbrot, vollkornbrot"), p("Brötchen", "🥐", ["brot"], "brötchen, croissant, croissants, semmeln, brezel, brezeln"),
        // Milch
        p("Milch", "🥛", ["milch"], "milch, hafermilch, sojamilch"), p("Käse", "🧀", ["milch"], "käse, gouda, mozzarella, parmesan, feta"),
        p("Joghurt", "🥣", ["milch"], "joghurt, quark, skyr"), p("Butter", "🧈", ["milch"], "butter, margarine"),
        p("Sahne", "🥛", ["milch"], "sahne, schmand, frischkäse"), p("Eier", "🥚", ["milch", "vorrat"], "eier, ei"),
        // Fleisch & Fisch
        p("Hähnchen", "🍗", ["fleisch"], "hähnchen, hühnchen, hähnchenbrust, pute"), p("Hackfleisch", "🥩", ["fleisch"], "hackfleisch, hack, rinderhack, steak, fleisch"),
        p("Wurst", "🌭", ["fleisch"], "wurst, salami, schinken, würstchen"), p("Fisch", "🐟", ["fleisch", "tk"], "fisch, lachs, thunfisch, garnelen"),
        p("Tofu", "🫘", ["fleisch", "vorrat"], "tofu, tempeh"),
        // Vorrat
        p("Nudeln", "🍝", ["vorrat"], "nudeln, pasta, spaghetti, penne"), p("Reis", "🍚", ["vorrat"], "reis, couscous, quinoa"),
        p("Mehl", "🌾", ["vorrat"], "mehl, zucker, hefe, backpulver"), p("Öl", "🫒", ["vorrat"], "öl, olivenöl, essig"),
        p("Salz & Gewürze", "🧂", ["vorrat"], "salz, pfeffer, gewürze, paprikapulver, curry"), p("Konserven", "🥫", ["vorrat"], "dosentomaten, konserve, konserven, bohnen, kichererbsen, linsen, mais"),
        p("Müsli", "🥣", ["vorrat"], "müsli, haferflocken, cornflakes"), p("Kaffee", "☕️", ["vorrat", "getraenke"], "kaffee, kaffeebohnen, espresso"),
        p("Tee", "🍵", ["vorrat", "getraenke"], "tee"), p("Honig", "🍯", ["vorrat"], "honig, marmelade, nutella, erdnussbutter"),
        // Getränke
        p("Wasser", "💧", ["getraenke"], "wasser, sprudel, mineralwasser"), p("Saft", "🧃", ["getraenke"], "saft, orangensaft, apfelsaft"),
        p("Bier", "🍺", ["getraenke"], "bier, radler"), p("Wein", "🍷", ["getraenke"], "wein, rotwein, weißwein, sekt"),
        p("Limo", "🥤", ["getraenke"], "cola, limo, limonade, mate, eistee"),
        // Snacks / TK
        p("Schokolade", "🍫", ["snacks"], "schokolade, schoki, kekse, gummibärchen, süßigkeiten"), p("Chips", "🥨", ["snacks"], "chips, nüsse, cracker, salzstangen"),
        p("Eis", "🍨", ["tk", "snacks"], "eis, speiseeis"), p("Pizza (TK)", "🍕", ["tk"], "pizza, tiefkühlpizza, pommes, tk-gemüse, erbsen"),
        // Drogerie / Haushalt / Apotheke / Tier
        p("Zahnpasta", "🪥", ["drogerie"], "zahnpasta, zahnbürste, zahnseide"), p("Shampoo", "🧴", ["drogerie"], "shampoo, duschgel, seife, deo, creme, sonnencreme, rasierer"),
        p("Toilettenpapier", "🧻", ["drogerie", "haushalt"], "klopapier, toilettenpapier, taschentücher, küchenrolle"),
        p("Spülmittel", "🧽", ["haushalt"], "spülmittel, spülmaschinentabs, tabs, schwamm, schwämme, putzmittel, reiniger"),
        p("Waschmittel", "🫧", ["haushalt", "drogerie"], "waschmittel, weichspüler"), p("Müllbeutel", "🗑️", ["haushalt"], "müllbeutel, mülltüten, alufolie, frischhaltefolie, backpapier"),
        p("Kerzen", "🕯️", ["haushalt"], "kerzen, teelichter, servietten"),
        p("Schmerzmittel", "💊", ["apotheke"], "ibuprofen, paracetamol, aspirin, tabletten, pflaster, nasenspray, vitamine, medikamente"),
        p("Tierfutter", "🐾", ["tier"], "katzenfutter, hundefutter, katzenstreu, tierfutter, leckerli"),
        // DIY / Garten
        p("Schrauben", "🔩", ["diy"], "schraube, schrauben, dübel, nägel, muttern"), p("Werkzeug", "🔧", ["diy"], "hammer, schraubenzieher, schraubendreher, akkuschrauber, bohrer, zange, säge, werkzeug, wasserwaage"),
        p("Farbe", "🎨", ["diy"], "farbe, wandfarbe, lack, pinsel, farbrolle, abdeckband, malerkrepp"),
        p("Holz", "🪵", ["diy"], "holz, bretter, leisten, spanplatte, sperrholz"), p("Kleber", "🧪", ["diy", "buero"], "kleber, sekundenkleber, silikon, panzertape, klebeband, gaffa"),
        p("Schleifpapier", "🪚", ["diy"], "schleifpapier, sandpapier"), p("Glühbirne", "💡", ["diy", "technik"], "glühbirne, leuchtmittel, led-lampe, lampe"),
        p("Blumenerde", "🌱", ["garten"], "blumenerde, erde, dünger, samen, saatgut, pflanzen, blumen, topf, blumentopf"),
        // Technik / Büro
        p("Batterien", "🔋", ["technik", "drogerie"], "batterien, batterie, akkus"), p("Kabel", "🔌", ["technik", "diy"], "kabel, ladekabel, usb-c, adapter, verlängerungskabel, mehrfachsteckdose"),
        p("Kopfhörer", "🎧", ["technik"], "kopfhörer, maus, tastatur, festplatte, ssd, sd-karte, usb-stick, hdmi"),
        p("Papier", "📄", ["buero"], "papier, druckerpapier, notizbuch, block, briefumschläge, umschläge"),
        p("Stifte", "✏️", ["buero"], "stifte, kugelschreiber, bleistift, marker, textmarker, edding, post-its, tesafilm"),
        p("Druckerpatrone", "🖨️", ["buero", "technik"], "druckerpatrone, toner, patronen"),
        // Kleidung
        p("Socken", "🧦", ["kleidung"], "socken, unterwäsche, t-shirt, shirt, pullover, hose, jacke, schuhe"),
    ]

    /// Finds catalog products in a text. Compound nouns match by suffix ("Vollmilch" → Milch).
    public static func products(in text: String) -> [(word: String, product: CatalogProduct)] {
        var out: [(String, CatalogProduct)] = []
        var seen = Set<String>()
        for raw in words(text) {
            let w = raw.lowercased()
            guard w.count >= 2 else { continue }
            if let prod = match(w) {
                let key = prod.name
                if seen.insert(key).inserted {
                    out.append((raw.prefix(1).uppercased() + raw.dropFirst(), prod))
                }
            }
        }
        return out
    }

    static func match(_ w: String) -> CatalogProduct? {
        if let p = byKeyword[w] { return p }
        // Compound words: the German head noun is at the end ("holzschrauben", "vollmilch"). The longest one wins.
        var end = w.dropFirst()
        while end.count >= 5 {
            if let p = byKeyword[String(end)] { return p }
            end = end.dropFirst()
        }
        return nil
    }

    /// Runs for every word of a note, so no walk through the whole catalogue. The first product keeps a shared keyword.
    private static let byKeyword: [String: CatalogProduct] = {
        var out: [String: CatalogProduct] = [:]
        for p in products { for k in p.keywords where out[k] == nil { out[k] = p } }
        return out
    }()

    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: { !($0.isLetter || $0 == "-") }).map(String.init)
    }

    /// Category guess for a free-text item the user typed into the shopping list.
    public static func guess(_ name: String) -> (emoji: String, categories: [String]) {
        if let m = products(in: name).first { return (m.product.emoji, Array(m.product.categories.prefix(2))) }
        return ("🛒", ["sonstiges"])
    }
}

/// Shopping list as text / HTML (for the clipboard and Apple Notes).
public enum ShoppingExport {
    static func groups(_ items: [ShoppingItem]) -> [(String, [ShoppingItem])] {
        let open = items.filter { !$0.done }
        var out: [(String, [ShoppingItem])] = []
        for cat in Catalog.categories {
            let xs = open.filter { $0.categoryID == cat.id }
            if !xs.isEmpty { out.append(("\(cat.emoji) \(cat.name)", xs)) }
        }
        let known = Set(Catalog.categories.map(\.id))
        let rest = open.filter { !known.contains($0.categoryID) }
        if !rest.isEmpty { out.append(("Sonstiges", rest)) }
        return out
    }

    static func line(_ i: ShoppingItem) -> String {
        i.note.map { "\(i.name) (\($0))" } ?? i.name
    }

    public static func text(_ items: [ShoppingItem], title: String = "Einkaufsliste") -> String {
        var s = title + "\n"
        for (name, xs) in groups(items) {
            s += "\n" + name + "\n" + xs.map { "- " + line($0) }.joined(separator: "\n") + "\n"
        }
        return s
    }

    public static func html(_ items: [ShoppingItem], title: String = "Einkaufsliste") -> String {
        func esc(_ t: String) -> String {
            t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        var s = "<h1>\(esc(title))</h1>"
        let open = groups(items)
        if open.isEmpty { s += "<div>Alles eingekauft ✓</div>" }
        for (name, xs) in open {
            s += "<h3>\(esc(name))</h3><ul>" + xs.map { "<li>\(esc(line($0)))</li>" }.joined() + "</ul>"
        }
        return s
    }
}
