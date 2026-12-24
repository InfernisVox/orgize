import CryptoKit
import Foundation

// Shared shopping list over the same encrypted relay as „Gemeinsam kochen“ (page /e/<id> in orgize-share).
//   {t: "list",   items: [item], by}   first event: the whole list
//   {t: "item",   item, by}            added, changed or ticked (the last one wins, per item)
//   {t: "remove", id, by}

public struct SharedItem: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var emoji: String
    public var cat: String
    public var note: String
    public var done: Bool

    public init(_ i: ShoppingItem) {
        id = i.id.uuidString; name = String(i.name.prefix(120)); emoji = i.emoji
        cat = Catalog.category(i.categoryID).name
        note = String((i.note ?? "").prefix(80)); done = i.done
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys, _ n: Int) -> String {
            String(((try? c.decode(String.self, forKey: k)) ?? "").components(separatedBy: .controlCharacters).joined(separator: " ").prefix(n))
        }
        id = s(.id, 40); name = s(.name, 120).trimmingCharacters(in: .whitespaces); emoji = s(.emoji, 8)
        cat = s(.cat, 60); note = s(.note, 80); done = (try? c.decode(Bool.self, forKey: .done)) ?? false
    }
}

public enum ShoppingEvent: Codable, Equatable, Sendable {
    case list([SharedItem], by: String)
    case item(SharedItem, by: String)
    case remove(id: String, by: String)
    case hello(by: String, was: String?)
    case unknown

    enum CodingKeys: String, CodingKey { case t, items, item, id, by, was }
    /// The item it is about (nil for the whole list or people).
    public var itemID: String? { switch self { case .item(let i, _): i.id; case .remove(let id, _): id; default: nil } }
    public var by: String {
        switch self { case .list(_, let b), .item(_, let b), .remove(_, let b), .hello(let b, _): b; case .unknown: "" }
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func name(_ k: CodingKeys) -> String { String(((try? c.decode(String.self, forKey: k)) ?? "").prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let by = name(.by)
        switch try c.decode(String.self, forKey: .t) {
        case "list": self = .list(Array(try c.decode([SharedItem].self, forKey: .items).prefix(ShoppingMerge.maxItems)), by: by)
        case "item": self = .item(try c.decode(SharedItem.self, forKey: .item), by: by)
        case "remove": self = .remove(id: try c.decode(String.self, forKey: .id), by: by)
        case "hello": let w = name(.was); self = .hello(by: by, was: w.isEmpty ? nil : w)
        default: self = .unknown
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(by, forKey: .by)
        switch self {
        case .list(let l, _): try c.encode("list", forKey: .t); try c.encode(l, forKey: .items)
        case .item(let i, _): try c.encode("item", forKey: .t); try c.encode(i, forKey: .item)
        case .remove(let id, _): try c.encode("remove", forKey: .t); try c.encode(id, forKey: .id)
        case .hello(_, let was): try c.encode("hello", forKey: .t); try c.encodeIfPresent(was, forKey: .was)
        case .unknown: try c.encode("unknown", forKey: .t)
        }
    }
}

/// What everyone in the session knows, and the steps between that and the list in orguys.
public struct ShoppingMerge: Sendable {
    public static let maxItems = 500
    public private(set) var known: [UUID: SharedItem] = [:]
    public private(set) var removed: Set<UUID> = []
    public init() {}

    /// Takes an event in and says which items changed.
    public mutating func take(_ e: ShoppingEvent) {
        switch e {
        case .list(let l, _): for i in l { put(i) }
        case .item(let i, _): put(i)
        case .remove(let id, _): if let u = UUID(uuidString: id) { known[u] = nil; removed.insert(u) }
        case .hello, .unknown: break
        }
    }
    private mutating func put(_ i: SharedItem) {
        guard let u = UUID(uuidString: i.id), !i.name.isEmpty, known[u] != nil || known.count < Self.maxItems else { return }
        known[u] = i; removed.remove(u)
    }

    /// Brings the list in orguys to the shared state. Items only orguys knows stay (they are sent afterwards).
    public func apply(to list: [ShoppingItem]) -> [ShoppingItem] {
        var out = list.filter { !removed.contains($0.id) }
        let have = Dictionary(out.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, s) in known.sorted(by: { ($0.value.name, $0.key.uuidString) < ($1.value.name, $1.key.uuidString) }) {
            if let i = have[id] {
                guard SharedItem(out[i]) != s else { continue }
                if out[i].name != s.name { out[i].name = s.name; out[i].emoji = s.emoji.isEmpty ? Catalog.guess(s.name).emoji : s.emoji }
                out[i].done = s.done
                if (out[i].note ?? "") != s.note { out[i].note = s.note.isEmpty ? nil : s.note; out[i].quantities = Quantity.list(from: s.note) }
            } else {
                let g = Catalog.guess(s.name)
                let cat = Catalog.categories.first { $0.name == s.cat }?.id ?? g.categories.first ?? "sonstiges"
                var n = ShoppingItem(id: id, name: s.name, emoji: s.emoji.isEmpty ? g.emoji : s.emoji, categoryID: cat)
                n.done = s.done
                if !s.note.isEmpty { n.note = s.note; n.quantities = Quantity.list(from: s.note) }
                out.append(n)
            }
        }
        return out
    }

    /// Events that tell the others about changes made in orguys; from then on they count as known.
    public mutating func changes(in list: [ShoppingItem], by: String) -> [ShoppingEvent] {
        var out: [ShoppingEvent] = []
        for i in list.prefix(Self.maxItems) {
            let s = SharedItem(i)
            if known[i.id] != s { known[i.id] = s; removed.remove(i.id); out.append(.item(s, by: by)) }
        }
        let ids = Set(list.map(\.id))
        for id in known.keys where !ids.contains(id) { known[id] = nil; removed.insert(id); out.append(.remove(id: id.uuidString, by: by)) }
        return out
    }
}

public extension CookShareCrypto {
    static func sealValue<T: Encodable>(_ v: T, key: SymmetricKey) throws -> String {
        guard let c = try AES.GCM.seal(try JSONEncoder().encode(v), using: key).combined else { throw Failure.badBlob }
        return Base64URL.encode(c)
    }
    static func openValue<T: Decodable>(_ type: T.Type, _ blob: String, key: SymmetricKey) throws -> T {
        guard let d = Base64URL.decode(blob), d.count > 28 else { throw Failure.badBlob }
        return try JSONDecoder().decode(type, from: try AES.GCM.open(try AES.GCM.SealedBox(combined: d), using: key))
    }
    /// https://server/e/<id>#<key>
    static func listLink(server: URL, id: String, key: String) -> URL? { URL(string: "\(server.absoluteString)/e/\(id)#\(key)") }
}
