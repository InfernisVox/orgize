import Foundation
import Testing
@testable import OrguysCore

@Suite struct BoardClipAndTagTests {
    @Test func copyKeepsStructureButNotOutsideLinks() throws {
        var d = AppData()
        let p = Project(name: "A", colorIndex: 0)
        var a = TaskItem(title: "A", position: Point(x: 100, y: 50)); a.projectID = p.id; a.googleEventID = "g1"; a.isFocus = true
        var b = TaskItem(title: "B", position: Point(x: 300, y: 90)); b.parentID = a.id
        let c = TaskItem(title: "C")
        d.projects = [p]; d.tasks = [a, b, c]
        d.dependencies = [Dependency(from: a.id, to: b.id), Dependency(from: b.id, to: c.id)]
        let clip = try #require(TaskClip(ids: [a.id, b.id], in: d)?.encoded().flatMap(TaskClip.decode))
        let (tasks, deps) = clip.pasted(at: Point(x: 0, y: 0), projectID: p.id, sortIndex: 7, people: [])
        #expect(tasks.map(\.title) == ["A", "B"])
        #expect(Set(tasks.map(\.id)).isDisjoint(with: [a.id, b.id]))
        #expect(tasks[1].parentID == tasks[0].id)
        #expect(tasks[1].position == Point(x: 200, y: 40))
        #expect(tasks[0].googleEventID == nil && !tasks[0].isFocus)
        #expect(deps.count == 1 && deps[0].from == tasks[0].id && deps[0].to == tasks[1].id)
        #expect(TaskClip(ids: [UUID()], in: d) == nil)
    }

    @Test func tagsIgnoreCaseAndHash() {
        var n = Note(body: "x")
        n.add(tag: " #DIY "); n.add(tag: "diy"); n.add(tag: "  ")
        #expect(n.tags == ["DIY"])
        var m = Note(body: "y"); m.add(tag: "diy"); m.add(tag: "Arbeit")
        #expect(NoteTags.counts([n, m]).map(\.count) == [2, 1])
        n.remove(tag: "diy")
        #expect(n.tags == nil)
    }

    @Test func oldNotesWithoutTagsStillLoad() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Note(body: "alt"))) as! [String: Any]
        json["tags"] = nil
        let n = try JSONDecoder().decode(Note.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(n.tags == nil && n.body == "alt")
    }

    @Test func notesExportDropsTickedItems() {
        var milk = ShoppingItem(name: "Milch", emoji: "🥛", categoryID: "milch")
        let html1 = ShoppingExport.html([milk])
        milk.done = true
        #expect(html1.contains("Milch") && !ShoppingExport.html([milk]).contains("Milch"))
    }
}
