import Foundation

/// What an ingredient does in a dish. A small local model only has to name the roles
/// (it does that reliably); the concrete replacements come from this hand-made table.
public enum FlavorRole: String, CaseIterable, Sendable {
    case säure, süße, salz, umami, fett, bindung, gelieren, lockern, wein, schärfe
    case kräuterfrische, zitrusaroma, rauch, cremig, knusprig, würze

    public var label: String {
        switch self {
        case .säure: "Säure"; case .süße: "Süße"; case .salz: "Salz"; case .umami: "Umami"; case .fett: "Fett"
        case .bindung: "Bindung"; case .gelieren: "Gelieren"; case .lockern: "Lockerheit"; case .wein: "Weinaroma"
        case .schärfe: "Schärfe"; case .kräuterfrische: "Kräuterfrische"; case .zitrusaroma: "Zitrusaroma"
        case .rauch: "Rauch"; case .cremig: "Cremigkeit"; case .knusprig: "Knusprigkeit"; case .würze: "Würze"
        }
    }

    /// "ROLLEN: umami, salz" (model answer) → roles, in order, at most three.
    public static func parse(_ text: String) -> [FlavorRole] {
        let line = text.components(separatedBy: .newlines).first { $0.lowercased().contains("rollen") } ?? text
        let body = line.components(separatedBy: ":").dropFirst().joined(separator: ":")
        var out: [FlavorRole] = []
        for w in (body.isEmpty ? line : body).lowercased().components(separatedBy: CharacterSet(charactersIn: ",;/ ")) {
            let t = w.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            if let r = FlavorRole(rawValue: t), !out.contains(r) { out.append(r) }
        }
        return Array(out.prefix(3))
    }
}

extension Substitutions {
    /// Spec like `Substitutions.swap`; `a×name~1 EL` uses `1 EL` when the missing ingredient has no measurable unit.
    struct RoleSwap {
        let roles: Set<FlavorRole>
        let title: String
        let spec: String
        let why: String
        /// Like-for-like body (wine for wine, cream for cream): always the same amount.
        var scales = false
    }

    static func roleSwap(_ r: RoleSwap, for missing: RecipeIngredient) -> IngredientSwap {
        // Scale only spoon-sized amounts: "3 EL Fischsauce" → "3 EL Sojasauce", but 150 g Speck are no 150 g Sojasauce.
        let unit = (missing.unit ?? "").lowercased(), a = missing.amount ?? 0
        let canScale = missing.amount != nil && (r.scales || ["el", "tl", "msp", "prise"].contains(unit)
            || (["ml", "g", "cl"].contains(unit) && a <= 30) || (unit == "cl" && a <= 3))
        let spec = r.spec.components(separatedBy: " + ").map { part -> String in
            guard let tilde = part.range(of: "~") else { return part }
            let scaled = String(part[..<tilde.lowerBound]), fallback = String(part[tilde.upperBound...])
            if canScale { return scaled }
            let name = scaled.components(separatedBy: "×").last ?? scaled
            return "\(fallback):\(name)"
        }.joined(separator: " + ")
        return swap(r.title, spec, r.why)
    }

    /// Replacements doing the same job, best first: covering the most important roles, then using what the recipe
    /// already has. Never the missing ingredient itself; never one already offered (`exclude` titles).
    public static func forRoles(_ roles: [FlavorRole], missing: RecipeIngredient, recipeIngredients: [String],
                                exclude: [String] = [], limit: Int = 3) -> [IngredientSwap] {
        guard !roles.isEmpty else { return [] }
        let missingWords = Set(normalize(missing.name).split(separator: " ").map(String.init).filter { $0.count > 3 })
        let have = recipeIngredients.map(normalize)
        let excluded = Set(exclude.map { $0.lowercased() })
        let scored: [(Double, IngredientSwap)] = roleTable.compactMap { r in
            var score = 0.0
            guard r.roles.contains(roles[0]) else { return nil } // must do the main job
            for (i, role) in roles.enumerated() where r.roles.contains(role) { score += [3, 2, 1][i] }
            let s = roleSwap(r, for: missing)
            let names = s.parts.map { normalize($0.name) }
            if names.contains(where: { n in missingWords.contains { n.contains($0) } }) { return nil }
            if excluded.contains(s.title.lowercased()) { return nil }
            if names.contains(where: { n in have.contains { h in h.contains(n) || n.contains(h) } }) { score += 1.5 }
            score -= Double(r.roles.subtracting(roles).count) // brings in other things too
            return (score, s)
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map { $0.1 }
    }

    static let roleTable: [RoleSwap] = [
        // umami & salt
        .init(roles: [.umami, .salz], title: "Sojasauce", spec: "1×Sojasauce~1 EL", why: "Bringt Salz und tiefes Umami."),
        .init(roles: [.umami, .salz], title: "Miso", spec: "0.5×Misopaste~1 TL + 0.5×Wasser~1 EL", why: "Fermentiert, salzig und rund."),
        .init(roles: [.umami, .süße], title: "Tomatenmark", spec: "0.5×Tomatenmark~1 EL", why: "Konzentriertes Umami mit etwas Süße."),
        .init(roles: [.umami, .salz], title: "Parmesan", spec: "2 EL:geriebener Parmesan", why: "Gereifter Käse: viel Umami und Salz."),
        .init(roles: [.umami, .säure, .salz], title: "Worcestershiresauce", spec: "0.5×Worcestershiresauce~1 TL", why: "Umami, Säure und Würze in einem."),
        .init(roles: [.umami, .salz, .fett, .rauch], title: "Durchwachsener Speck", spec: "1×durchwachsener Speck~50 g", why: "Fett, Salz und Röstaroma."),
        .init(roles: [.salz], title: "Salz", spec: "1 Prise:Salz", why: "Wenn es nur ums Salz geht."),
        .init(roles: [.salz, .säure], title: "Kapern", spec: "1 EL:Kapern, gehackt", why: "Salzig-säuerlich."),
        // acidity & citrus
        .init(roles: [.säure, .zitrusaroma], title: "Zitronensaft", spec: "1×Zitronensaft~1 EL", why: "Frische Säure.", scales: true),
        .init(roles: [.säure], title: "Weißweinessig", spec: "0.5×Weißweinessig~1 TL", why: "Klare Säure, sparsam dosieren."),
        .init(roles: [.säure, .süße, .umami], title: "Balsamico", spec: "0.5×Balsamico~1 EL", why: "Säure mit Süße und Tiefe."),
        .init(roles: [.zitrusaroma, .kräuterfrische], title: "Zitronenabrieb", spec: "1 TL:Zitronenabrieb", why: "Das ätherische Zitrusaroma steckt in der Schale."),
        .init(roles: [.zitrusaroma, .säure], title: "Limette", spec: "1 TL:Limettenabrieb + 1 EL:Limettensaft", why: "Aroma aus der Schale, Säure aus dem Saft."),
        // sweetness
        .init(roles: [.süße], title: "Zucker", spec: "0.5×Zucker~1 TL", why: "Reine Süße."),
        .init(roles: [.süße], title: "Honig", spec: "0.75×Honig~1 EL", why: "Süßt und macht Saucen glänzend."),
        // wine
        .init(roles: [.wein, .säure], title: "Trockener Weißwein", spec: "1×trockener Weißwein~3 EL", why: "Weinaroma und Säure.", scales: true),
        .init(roles: [.wein, .süße], title: "Trockener Sherry", spec: "1×trockener Sherry~2 EL", why: "Nussiges Weinaroma, sehr vielseitig.", scales: true),
        .init(roles: [.wein, .säure, .umami], title: "Brühe + Essig", spec: "1×Brühe~3 EL + 1 Spritzer:Essig", why: "Ohne Alkohol: Tiefe aus der Brühe, Säure aus dem Essig.", scales: true),
        .init(roles: [.wein, .süße, .säure], title: "Traubensaft + Essig", spec: "1×Traubensaft~3 EL + 1 Spritzer:Essig", why: "Ohne Alkohol: Frucht und Säure wie Wein.", scales: true),
        // binding, gelling, leavening
        .init(roles: [.bindung, .gelieren], title: "Speisestärke", spec: "1 EL:Speisestärke + 2 EL:kaltes Wasser", why: "Bindet beim Aufkochen."),
        .init(roles: [.gelieren], title: "Gelatine", spec: "1 Blatt pro 100 ml:Gelatine", why: "Geliert zuverlässig (nicht vegan)."),
        .init(roles: [.gelieren, .süße], title: "Gelierzucker 2:1", spec: "1 EL pro 100 ml:Gelierzucker 2:1", why: "Pektin geliert, süßt mit."),
        .init(roles: [.bindung], title: "Leinsamen-Ei", spec: "1 EL pro Ei:Leinsamen, gemahlen + 3 EL pro Ei:Wasser", why: "Quillt auf und bindet Teige."),
        .init(roles: [.bindung, .süße], title: "Banane / Apfelmus", spec: "60 g pro Ei:zerdrückte Banane oder Apfelmus", why: "Bindet und hält süße Teige saftig."),
        .init(roles: [.lockern], title: "Backpulver", spec: "1 TL:Backpulver", why: "Treibt den Teig."),
        .init(roles: [.lockern, .säure], title: "Natron + Zitrone", spec: "½ TL:Natron + 1 EL:Zitronensaft", why: "Natron treibt mit Säure."),
        .init(roles: [.lockern], title: "Sprudelwasser", spec: "3 EL:Sprudelwasser", why: "Kohlensäure macht Teig luftig."),
        // fat & creaminess
        .init(roles: [.fett, .cremig], title: "Butter", spec: "1×Butter~1 EL", why: "Fett und runder Geschmack."),
        .init(roles: [.fett], title: "Olivenöl", spec: "0.75×Olivenöl~1 EL", why: "Fett ohne Milcheiweiß."),
        .init(roles: [.cremig, .fett], title: "Sahne", spec: "1×Sahne~3 EL", why: "Cremiger Körper.", scales: true),
        .init(roles: [.cremig, .säure], title: "Joghurt / Schmand", spec: "1×Schmand~2 EL", why: "Cremig mit leichter Säure.", scales: true),
        .init(roles: [.cremig, .salz, .säure], title: "Hirtenkäse", spec: "1×Hirtenkäse~50 g", why: "Salzig, cremig, leicht säuerlich.", scales: true),
        .init(roles: [.cremig], title: "Frischkäse", spec: "1×Frischkäse~2 EL", why: "Cremig und mild.", scales: true),
        // heat, herbs, spice, smoke, crunch
        .init(roles: [.schärfe], title: "Chiliflocken", spec: "½ TL:Chiliflocken", why: "Schärfe ohne viel Eigengeschmack."),
        .init(roles: [.schärfe, .kräuterfrische], title: "Ingwer", spec: "1 TL:frischer Ingwer, gerieben", why: "Frische Schärfe."),
        .init(roles: [.kräuterfrische], title: "Petersilie", spec: "2 EL:glatte Petersilie, gehackt", why: "Grüne Frische."),
        .init(roles: [.kräuterfrische, .zitrusaroma], title: "Koriander + Limette", spec: "2 EL:Koriander + 1 TL:Limettenabrieb", why: "Frisch und zitronig."),
        .init(roles: [.würze], title: "Currypulver", spec: "0.5×Currypulver~1 TL", why: "Warme Gewürzmischung."),
        .init(roles: [.würze, .rauch], title: "Geräuchertes Paprikapulver", spec: "0.5×geräuchertes Paprikapulver~½ TL", why: "Warm und rauchig."),
        .init(roles: [.würze], title: "Koriandersaat + Paprika", spec: "0.5×gemahlener Koriander~½ TL + 0.5×Paprikapulver~½ TL", why: "Erdig-warm."),
        .init(roles: [.rauch, .salz, .fett], title: "Speck", spec: "30 g:Räucherspeck", why: "Rauch und Fett."),
        .init(roles: [.knusprig], title: "Geröstete Semmelbrösel", spec: "3 EL:Semmelbrösel, in Butter geröstet", why: "Knusprig und nussig."),
        .init(roles: [.knusprig, .fett], title: "Geröstete Nüsse", spec: "2 EL:Nüsse, geröstet und gehackt", why: "Biss und Röstaroma."),
    ]
}
