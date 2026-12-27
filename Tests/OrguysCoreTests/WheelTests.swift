import Foundation
import Testing
@testable import OrguysCore

private struct Seeded: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
}

struct WheelTests {
    private func entries(_ n: Int) -> [WheelEntry] { (0..<n).map { WheelEntry(title: "\($0)") } }

    @Test func spinStopsOnTheWinner() {
        for n in 1...12 {
            for w in 0..<n {
                for (off, cw) in [(0.0, true), (0.5, false), (1.0, true)] {
                    let s = WheelSpin(from: 123.4, to: w, of: n, offset: off, clockwise: cw)
                    #expect(WheelSpin.field(at: s.end, of: n) == w)
                    #expect(s.angle(at: 0) == s.start && s.angle(at: s.duration) == s.end)
                    #expect((s.end > s.start) == cw)
                }
            }
        }
    }

    @Test func spinRunsSmoothlyAndComesToRest() {
        let s = WheelSpin(from: 0, to: 3, of: 8, offset: 0.5)
        var last = s.angle(at: s.windUp)
        for i in 1...500 {
            let t = s.windUp + (s.duration - s.windUp) * Double(i) / 500
            let a = s.angle(at: t)
            #expect(a >= last && a - last < 20)
            last = a
        }
        #expect(abs(s.speed(at: s.duration - 0.05)) < 5)
        #expect(s.pointer(at: s.duration + 1) == 0)
    }

    @Test func pushingByHand() {
        let right = CGVector(dx: 100, dy: 0), below = CGVector(dx: 0, dy: 100)
        #expect(abs(WheelPush.turned(from: right, to: below) - 90) < 0.001)
        #expect(abs(WheelPush.turned(from: below, to: right) + 90) < 0.001)
        // Across the left side, where the angle jumps from 180° to −180°.
        #expect(abs(WheelPush.turned(from: CGVector(dx: -100, dy: 1), to: CGVector(dx: -100, dy: -1)) - 1.146) < 0.01)
        #expect(WheelPush.direction(at: right, velocity: CGSize(width: 0, height: 800), moved: 10) == true)
        #expect(WheelPush.direction(at: right, velocity: CGSize(width: 0, height: -800), moved: 10) == false)
        #expect(WheelPush.direction(at: right, velocity: .zero, moved: -60) == false)
        #expect(WheelPush.direction(at: right, velocity: CGSize(width: 900, height: 0), moved: 5) == nil)
    }

    @Test func lastResultsSitOut() {
        let e = entries(10)
        let r = WheelDraw.ready(e, recent: e.prefix(7).map(\.id))
        #expect(r.map(\.title) == ["0", "1", "7", "8", "9"])
        #expect(WheelDraw.ready(entries(2), recent: []).count == 2)
        let three = entries(3)
        #expect(WheelDraw.ready(three, recent: three.map(\.id)).count == 2)
        let two = entries(2)
        #expect(WheelDraw.ready(two, recent: two.map(\.id)).count == 2)
    }

    @Test func fieldsKeepTheirPlaceAndAreCapped() {
        var g = Seeded(s: 1)
        let n = WheelDraw.maxFields, e = entries(n + 8)
        #expect(WheelDraw.fields(entries(62), using: &g).count == 62) // the whole list
        let first = WheelDraw.fields(e, using: &g)
        #expect(first.count == n && Set(first.map(\.id)).count == n)
        let next = WheelDraw.fields(e.filter { $0.id != first[4].id }, keeping: first, using: &g)
        #expect(next.count == n && Set(next.map(\.id)).count == n)
        #expect(next[4] != first[4] && next[3] == first[3] && next[5] == first[5])
    }

    @Test func onlyWhatWasPicked() {
        let e = entries(10), three = Set(e.prefix(3).map(\.id))
        // Nothing picked: all but the last results. Picked: exactly those, even if drawn lately.
        #expect(WheelDraw.pool(e, picked: [], recent: [e[0].id], drawn: []).count == 9)
        #expect(Set(WheelDraw.pool(e, picked: three, recent: [e[0].id], drawn: []).map(\.id)) == three)
        #expect(WheelDraw.pool(e, picked: three, recent: [], drawn: [e[1].id]).map(\.title) == ["0", "2"])
        // Picked entries that are gone do not empty the wheel.
        #expect(WheelDraw.pool(e, picked: [UUID()], recent: [], drawn: []).count == 10)
    }

    @Test func highlightStopsOnTheWinner() {
        for n in [1, 2, 3, 7, 20, 62] { for w in 0..<n {
            let r = WheelRun(to: w, of: n, from: n / 2)
            #expect(r.index(at: 0) == n / 2 && r.index(at: r.duration) == w && r.index(at: r.duration - 0.5) == w)
            #expect(r.duration > 3.5 && r.duration < 6.5)
            #expect(r.shade(w, at: r.duration) == 0)
            if n > 1 { #expect(r.shade((w + 1) % n, at: r.duration) == 1 && r.shade(n / 2, at: 0) == 0) }
        } }
    }

    @Test func highlightVisitsAllAndSlowsDown() {
        let r = WheelRun(to: 5, of: 30)
        #expect(Set(stride(from: 0, to: 2.0, by: 0.002).map { r.index(at: $0) }).count == 30)
        let gaps = zip(r.onsets.dropFirst(), r.onsets).map(-)
        #expect(gaps.allSatisfy { $0 > 0 } && gaps.first! < 0.04 && gaps.last! > 0.4)
        #expect(zip(gaps.dropFirst(), gaps).allSatisfy { $0 >= $1 - 1e-9 })
    }

    @Test func filmsCountForEachGenre() {
        var d = AppData()
        var seen = Movie(title: "Alt"); seen.watchedAt = Date()
        d.movies = [Movie(title: "A", genres: ["Komödie", "Drama"], minutes: 85), Movie(title: "B", genres: ["Drama"], minutes: 170), Movie(title: "C"), seen]
        let e = WheelEntry.entries(.movies, in: d), qs = WheelQuestion.all(for: .movies, e)
        #expect(Set(e.map(\.title)) == ["A", "B", "C"])
        #expect(qs.map(\.kind) == [.time, .group])
        var a = WheelAnswers(); a.group = "Drama"
        #expect(Set(e.filter(a.fits).map(\.title)) == ["A", "B"])
        a.maxMinutes = 90
        #expect(e.filter(a.fits).map(\.title) == ["A"])
    }

    @Test func soundsAreCleanAndShort() {
        for s in WheelSound.allCases {
            let x = s.samples()
            #expect(x.allSatisfy { abs($0) <= 0.95 } && x.contains { abs($0) > 0.2 }, "\(s)")
            // Starts and ends silent, otherwise it cracks.
            #expect(abs(x.first!) < 0.02 && abs(x.last!) < 0.02, "\(s)")
            #expect(Double(x.count) / WheelSound.rate < 2)
            let w = s.wav()
            #expect(w.count == 44 + x.count * 2 && w.prefix(4) == Data("RIFF".utf8))
        }
        #expect(Double(WheelSound.tick.samples().count) / WheelSound.rate < 0.06)
    }

    @Test func dateNightAlwaysHasAnAnswer() {
        var d = AppData(); d.wheel.seed(); d.wheel.seed()
        #expect(d.wheel.lists.count == 1)
        let list = d.wheel.lists[0], source = WheelSource.list(list.id)
        #expect(list.items.count == 62 && Set(list.items.map(\.title)).count == 62)
        #expect(list.items.allSatisfy { $0.category != nil && $0.cost != nil && $0.time != nil && $0.title.count <= 32 })
        let e = WheelEntry.entries(source, in: d), qs = WheelQuestion.all(for: source, e)
        #expect(qs.map(\.kind) == [.time, .cost, .group])
        // Every time × budget leaves a real choice.
        for t in qs[0].options { for c in qs[1].options {
            let a = qs[1].apply(c.answer, to: qs[0].apply(t.answer, to: WheelAnswers()))
            #expect(e.filter(a.fits).count >= 4, "\(t.label) \(c.label)")
        } }
    }

    @Test func doneItemsLeaveTheWheel() {
        var d = AppData(); d.wheel.seed()
        d.wheel.lists[0].items[0].doneAt = Date()
        let e = WheelEntry.entries(.list(d.wheel.lists[0].id), in: d)
        #expect(e.count == d.wheel.lists[0].items.count - 1)
    }

    @Test func recipesAndTasks() {
        var d = AppData()
        var quick = Recipe(title: "Nudeln", totalMinutes: 20); quick.category = .main
        var slow = Recipe(title: "Braten", totalMinutes: 180); slow.category = .main
        var cake = Recipe(title: "Kuchen"); cake.category = .baking
        d.recipes = [quick, slow, cake]
        let e = WheelEntry.entries(.recipes, in: d)
        var a = WheelAnswers(); a.maxMinutes = 30
        #expect(e.filter(a.fits).map(\.title) == ["Nudeln"])

        let p = Project(name: "Haus", colorIndex: 0)
        d.projects = [p]
        let parent = TaskItem(title: "Umzug"), sub = TaskItem(title: "Kartons", parentID: parent.id)
        let first = TaskItem(title: "Zuerst"), later = TaskItem(title: "Danach")
        d.tasks = [parent, sub, first, later, TaskItem(title: "Fertig", status: .done)]
        d.dependencies = [Dependency(from: first.id, to: later.id)]
        d.migrateProjects()
        #expect(WheelEntry.entries(.tasks, in: d).map(\.title) == ["Kartons", "Zuerst"])
        #expect(WheelQuestion.all(for: .tasks, WheelEntry.entries(.tasks, in: d)).isEmpty)
    }

    @Test func savedAndOldFiles() throws {
        var d = AppData(); d.wheel.seed()
        let id = d.wheel.lists[0].items[2].id
        d.wheel.drew(id, from: .free)
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        #expect(try dec.decode(AppData.self, from: DataFile.encode(d)).wheel == d.wheel)
        #expect(try dec.decode(AppData.self, from: Data("{}".utf8)).wheel == WheelState())
    }

    @Test func pastedLines() {
        #expect(WheelItem.lines("- Kino\n\n2. Zoo\n  Eis essen ").map(\.title) == ["Kino", "Zoo", "Eis essen"])
        #expect(WheelItem.lines("3 Musketiere").map(\.title) == ["3 Musketiere"])
    }
}
