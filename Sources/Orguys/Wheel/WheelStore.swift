import SwiftUI
import OrguysCore

/// Where "Glücksrad" is: the choice of wheels, one wheel, or a list being edited.
enum WheelRoute: Hashable {
    case all, wheel(WheelSource), edit(UUID)
    var listID: UUID? {
        switch self { case .wheel(.list(let id)), .edit(let id): id; default: nil }
    }
}

extension AppStore {
    func wheelList(_ id: UUID?) -> WheelList? { data.wheel.lists.first { $0.id == id } }

    func wheelName(_ s: WheelSource) -> (emoji: String, name: String) {
        switch s {
        case .recipes: ("🍳", "Kochen")
        case .movies: ("🎬", "Filme")
        case .tasks: ("✅", "Aufgaben")
        case .free: ("🎡", "Freies Rad")
        case .list(let id): wheelList(id).map { ($0.emoji, $0.name) } ?? ("🎯", "Liste")
        }
    }

    func openWheel(_ s: WheelSource) { wheelRoute = .wheel(s); section = .wheel }

    func wheelDrew(_ id: UUID, from s: WheelSource) { mutate { $0.wheel.drew(id, from: s) } }

    // MARK: Lists

    @discardableResult
    func addWheelList(name: String, emoji: String, items: [WheelItem]) -> UUID {
        checkpoint("Liste anlegen", .wheel)
        let l = WheelList(name: name, emoji: emoji.isEmpty ? "🎯" : emoji, items: items)
        mutate { $0.wheel.lists.append(l) }
        return l.id
    }

    /// Name and symbol, typed live: no undo step per letter.
    func renameWheelList(_ id: UUID, name: String? = nil, emoji: String? = nil) {
        mutate { d in
            guard let i = d.wheel.lists.firstIndex(where: { $0.id == id }) else { return }
            if let name { d.wheel.lists[i].name = name }
            if let emoji { d.wheel.lists[i].emoji = emoji }
        }
    }

    func deleteWheelList(_ id: UUID) {
        checkpoint("Liste löschen", .wheel)
        if wheelRoute.listID == id { wheelRoute = .all }
        mutate { d in d.wheel.lists.removeAll { $0.id == id }; d.wheel.recent[id.uuidString] = nil }
        toast = Toast(text: "Liste gelöscht")
    }

    /// Adds the item, or replaces the one with the same id.
    func saveWheelItem(_ item: WheelItem, in list: UUID) {
        checkpoint("Idee sichern", .wheel)
        mutate { d in
            guard let l = d.wheel.lists.firstIndex(where: { $0.id == list }) else { return }
            if let i = d.wheel.lists[l].items.firstIndex(where: { $0.id == item.id }) { d.wheel.lists[l].items[i] = item }
            else { d.wheel.lists[l].items.append(item) }
        }
    }

    func deleteWheelItem(_ id: UUID, in list: UUID) {
        checkpoint("Idee löschen", .wheel)
        mutate { d in
            guard let l = d.wheel.lists.firstIndex(where: { $0.id == list }) else { return }
            d.wheel.lists[l].items.removeAll { $0.id == id }
        }
        toast = Toast(text: "Idee gelöscht")
    }

    /// Ticked-off ideas stay in the list with a date but off the wheel. `ids` nil = all of the list.
    func setWheelItemsDone(_ ids: Set<UUID>? = nil, in list: UUID, _ done: Bool) {
        checkpoint(done ? "Abhaken" : "Zurückholen", .wheel)
        mutate { d in
            guard let l = d.wheel.lists.firstIndex(where: { $0.id == list }) else { return }
            for i in d.wheel.lists[l].items.indices where ids?.contains(d.wheel.lists[l].items[i].id) ?? true {
                d.wheel.lists[l].items[i].doneAt = done ? Date() : nil
            }
        }
    }

    // MARK: Free wheel

    func addFreeWheelItems(_ text: String) {
        let new = WheelItem.lines(text)
        guard !new.isEmpty else { return }
        checkpoint("Eintrag hinzufügen", .wheel)
        mutate { $0.wheel.free += new }
    }

    func removeFreeWheelItems(_ ids: Set<UUID>) {
        checkpoint("Eintrag entfernen", .wheel)
        mutate { $0.wheel.free.removeAll { ids.contains($0.id) } }
    }

    /// The result was done: ideas and tasks are ticked off, recipes get "zuletzt gekocht".
    func finishWheelResult(_ id: UUID, from s: WheelSource) {
        switch s {
        case .list(let l): setWheelItemsDone([id], in: l, true); toast = Toast(text: "Als gemacht abgehakt")
        case .recipes:
            checkpoint("Als gekocht markieren", .recipes)
            updateRecipe(id) { $0.lastCookedAt = Date() }
            toast = Toast(text: "Als gekocht markiert")
        case .movies: setMovieSeen(id, true)
        case .tasks: if task(id)?.isDone == false { toggleDone(id); toast = Toast(text: "Aufgabe erledigt") }
        case .free: removeFreeWheelItems([id]); toast = Toast(text: "Vom Rad genommen")
        }
    }
}
