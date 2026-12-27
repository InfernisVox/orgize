import Testing
@testable import OrguysCore

@Suite("Reihenfolge der Icon-Leiste")
struct RailOrderTests {
    let standard = ["home", "projects", "recipes", "wheel", "movies"]

    @Test func keepsTheSavedOrder() {
        let saved = ["movies", "home", "wheel", "projects", "recipes"]
        #expect(RailOrder.merged(saved: saved, standard: standard) == saved)
        #expect(RailOrder.merged(saved: [], standard: standard) == standard)
    }

    @Test func repairsUnknownDoubleAndNewEntries() {
        #expect(RailOrder.merged(saved: ["wheel", "gone", "home", "wheel", "projects", "recipes"], standard: standard)
                == ["wheel", "movies", "home", "projects", "recipes"])
        #expect(RailOrder.merged(saved: ["recipes", "projects", "wheel", "movies"], standard: standard)
                == ["home", "recipes", "projects", "wheel", "movies"])
    }

    @Test func movesWithinBounds() {
        #expect(RailOrder.moved(standard, "movies", to: 0) == ["movies", "home", "projects", "recipes", "wheel"])
        #expect(RailOrder.moved(standard, "home", to: 2) == ["projects", "recipes", "home", "wheel", "movies"])
        #expect(RailOrder.moved(standard, "home", to: 99).last == "home")
        #expect(RailOrder.moved(standard, "wheel", to: -4).first == "wheel")
        #expect(RailOrder.moved(standard, "nope", to: 1) == standard)
    }

    @Test func dragDistancePicksTheSlot() {
        #expect(RailOrder.target(from: 1, distance: 20, pitch: 48, count: 5) == 1)
        #expect(RailOrder.target(from: 1, distance: 30, pitch: 48, count: 5) == 2)
        #expect(RailOrder.target(from: 1, distance: -500, pitch: 48, count: 5) == 0)
        #expect(RailOrder.target(from: 1, distance: 5000, pitch: 48, count: 5) == 4)
    }

    /// Whoever steps aside during the drag must stand where the drop puts them, or the icons jump.
    @Test func stepsAsideToWhereTheDropPutsThem() {
        for from in standard.indices {
            for target in standard.indices {
                let after = RailOrder.moved(standard, standard[from], to: target)
                for i in standard.indices where i != from {
                    #expect(after[i + RailOrder.shift(index: i, from: from, target: target)] == standard[i])
                }
                #expect(after[target] == standard[from])
            }
        }
    }
}
