import Foundation

/// The ingredient list of a recipe with each ingredient once: "Salz" from the filling, the salad and the
/// potatoes becomes one line with the whole amount to buy and, below it, what it is for ("Päckchen, Salat,
/// Kartoffeln"). The steps keep their own lines with the amount each one needs.
public struct IngredientTotal: Hashable, Sendable {
    public struct Amount: Hashable, Sendable {
        public var value: Double
        public var unit: String
    }
    public var name: String
    /// Summed per unit, in the order the units first appear ("1 EL + 1 TL" stays two).
    public var amounts: [Amount]
    /// What it is for when it was listed more than once, else the ingredient's own note.
    public var note: String?
    /// Positions of the merged ingredients in the recipe's list.
    public var indices: [Int]

    public func amountText(factor: Double) -> String? {
        amounts.isEmpty ? nil : amounts.map { RecipeFormat.amount($0.value * factor, unit: $0.unit) }.joined(separator: " + ")
    }
}

public enum IngredientTotals {
    public struct Item: Sendable {
        public var name: String
        public var amount: Double?
        public var unit: String?
        public var note: String?
        public init(name: String, amount: Double?, unit: String?, note: String?) {
            self.name = name; self.amount = amount; self.unit = unit; self.note = note
        }
    }

    public static func of(_ r: Recipe) -> [IngredientTotal] {
        merge(r.ingredients.map { Item(name: $0.name, amount: $0.amount, unit: $0.unit, note: $0.note) },
              parts: RecipeStructure.parts(notes: r.ingredients.map(\.note), steps: r.steps.map(\.text)))
    }

    public static func of(_ r: SharedRecipe) -> [IngredientTotal] {
        merge(r.ingredients.map { Item(name: $0.name.isEmpty ? $0.text : $0.name, amount: $0.amount, unit: $0.unit, note: $0.note) },
              parts: RecipeStructure.parts(notes: r.ingredients.map(\.note), steps: r.steps))
    }

    /// `parts`: lowercased names of the recipe's parts (see `RecipeStructure.parts`).
    public static func merge(_ items: [Item], parts: Set<String>) -> [IngredientTotal] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, it) in items.enumerated() {
            let key = it.name.trimmingCharacters(in: .whitespaces).lowercased()
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(i)
        }
        return order.map { key in
            let idx = members[key]!
            var amounts: [IngredientTotal.Amount] = []
            for i in idx {
                guard let a = items[i].amount else { continue }
                let unit = items[i].unit ?? ""
                if let k = amounts.firstIndex(where: { $0.unit.lowercased() == unit.lowercased() }) { amounts[k].value += a }
                else { amounts.append(.init(value: a, unit: unit)) }
            }
            let note = idx.count == 1 ? items[idx[0]].note : purpose(idx.map { items[$0].note }, parts: parts)
            return IngredientTotal(name: items[idx[0]].name, amounts: amounts, note: note, indices: idx)
        }
    }

    /// "Päckchen, Kartoffeln · frisch gehackt"; "Päckchen (fest), Salat"; without parts the distinct notes.
    static func purpose(_ notes: [String?], parts: Set<String>) -> String? {
        var labels: [String] = [], rests: [String?] = []
        var plain: [String] = []
        for n in notes {
            let pieces = (n ?? "").components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
            if let head = pieces.first, parts.contains(head.lowercased()) {
                labels.append(head)
                let rest = pieces.dropFirst().joined(separator: " · ")
                rests.append(rest.isEmpty ? nil : rest)
            } else if let n, !n.isEmpty {
                plain.append(n)
                labels.append(""); rests.append(n)
            } else {
                labels.append(""); rests.append(nil)
            }
        }
        guard labels.contains(where: { !$0.isEmpty }) else {
            var seen = Set<String>()
            let distinct = plain.filter { seen.insert($0.lowercased()).inserted }
            return distinct.isEmpty ? nil : distinct.joined(separator: ", ")
        }
        var out: [String] = []
        if Set(rests.map { $0 ?? "" }).count == 1 {
            var seen = Set<String>()
            out = labels.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            let text = out.joined(separator: ", ")
            return rests[0].map { text + " · " + $0 } ?? text
        }
        for (l, r) in zip(labels, rests) {
            let entry = l.isEmpty ? (r ?? "") : r.map { "\(l) (\($0))" } ?? l
            if !entry.isEmpty, !out.contains(entry) { out.append(entry) }
        }
        return out.joined(separator: ", ")
    }
}
