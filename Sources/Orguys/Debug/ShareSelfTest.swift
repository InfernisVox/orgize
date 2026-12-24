#if DEBUG
import AppKit
import OrguysCore

/// `orguys --share-selftest http://127.0.0.1:8787` (debug builds only): runs a real „Gemeinsam kochen“
/// session against the local orgize-share dev server with sample data. Prints the link, waits for
/// friends' ticks, sends one tick and a servings change itself, prints the result and ends the session.
@MainActor
enum ShareSelfTest {
    /// `--list-selftest <server>`: the same for the shared shopping list.
    private static func runList(_ address: String) {
        let store = AppStore(sample: true)
        store.updateShare { $0.serverURL = address; $0.displayName = "orguys-Test" }
        store.setNetwork(.cookShare, true)
        store.mutate { $0.shopping = [] }
        for t in ["2 l Milch", "Brot", "Bananen"] { store.addShoppingText(t) }
        store.onChanged = { ShoppingShareSession.shared.syncLocal() }
        func show(_ when: String) {
            print("LIST \(when):", store.data.shopping.map { "\($0.done ? "[x]" : "[ ]") \($0.emoji) \($0.name) \($0.quantities ?? []) \(Catalog.category($0.categoryID).name)" })
            fflush(stdout)
        }
        Task { @MainActor in
            let share = ShoppingShareSession.shared
            await share.start(store: store)
            print("STATUS \(share.status)\nLINK \(share.link?.absoluteString ?? "-")\nPIN \(share.pin ?? "-")")
            show("start")
            guard share.status == .live else { exit(2) }
            let wait = Double(ProcessInfo.processInfo.environment["SELFTEST_WAIT"] ?? "20") ?? 20
            for i in 1...4 {
                try? await Task.sleep(for: .seconds(wait / 4))
                show("\(i)/4 \(share.status) \(share.people)")
                if i == 1 { store.addShoppingText("Butter") }
            }
            await share.end()
            print("ENDED \(share.status)"); fflush(stdout)
            exit(0)
        }
        RunLoop.main.run()
    }

    static func runIfRequested() {
        if let i = CommandLine.arguments.firstIndex(of: "--list-selftest"), CommandLine.arguments.count > i + 1 {
            runList(CommandLine.arguments[i + 1]); return
        }
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--share-selftest"), args.count > i + 1 else { return }
        let store = AppStore(sample: true)
        store.updateShare { $0.serverURL = args[i + 1]; $0.displayName = "orguys-Test" }
        store.setNetwork(.cookShare, true)
        store.structureRecipes() // step ↔ ingredient links, like the app does at launch
        let share = CookShareSession(store: store)
        var pick = store.data.recipes.first(where: { !$0.steps.isEmpty })
        // SELFTEST_RECIPE=<part of a title>: share one of the user's own recipes instead of the sample.
        if let want = ProcessInfo.processInfo.environment["SELFTEST_RECIPE"], let real = DataFile.load(),
           let r = real.recipes.first(where: { $0.title.localizedCaseInsensitiveContains(want) }) {
            store.addRecipe(r); pick = r
        }
        guard let recipe = pick else { print("no recipe"); exit(1) }
        Task { @MainActor in
            let check = await ShareHTTP.check(server: store.data.share.server!)
            print("CHECK \(check.ok) \(check.message)")
            if ProcessInfo.processInfo.environment["SELFTEST_CHECK_ONLY"] != nil { fflush(stdout); exit(0) }
            _ = NSApplication.shared // a finished timer asks for attention
            let timers = CookTimers.shared
            timers.start("Kurz", minutes: 0.1, recipe: recipe.id) // finishes during the test
            // One runs before the link exists, one starts afterwards.
            timers.start("Reis", minutes: 12, recipe: recipe.id)
            await share.start(recipe: recipe, servings: recipe.servings)
            if let i = recipe.steps.firstIndex(where: { RecipeStructure.timerMinutes($0.text) != nil }) {
                timers.start(step: i, of: recipe, minutes: Double(RecipeStructure.timerMinutes(recipe.steps[i].text)!))
            }
            print("STATUS \(share.status)")
            print("LINK \(share.link?.absoluteString ?? "-")")
            print("PIN \(share.pin ?? "-")")
            fflush(stdout)
            guard share.status == .live else { exit(2) }
            let wait = Double(ProcessInfo.processInfo.environment["SELFTEST_WAIT"] ?? "12") ?? 12
            try? await Task.sleep(for: .seconds(wait))
            let r = store.recipe(recipe.id)!
            print("STEPS \(r.steps.map { $0.done ? "x" : "-" }.joined())")
            for t in timers.ordered { print("TIMER \(t.title) | \(Int(t.end.timeIntervalSinceNow)) s | by \(t.by ?? "-") | step \(t.stepID != nil) | rang \(t.rang)") }
            if let mine = timers.items.first(where: { $0.by == nil }) { print("STOP \(mine.title)"); timers.remove(mine.id) }
            print("PEOPLE \(share.people.joined(separator: ","))")
            print("SERVINGS \(share.remoteServings.map(String.init) ?? "-")")
            let last = r.steps.count - 1
            store.setStep(recipe.id, index: last, done: true)
            share.sendStep(index: last, done: true)
            share.sendServings(7)
            fflush(stdout)
            try? await Task.sleep(for: .seconds(3))
            print("STATUS-BEFORE-END \(share.status)")
            if ProcessInfo.processInfo.environment["SELFTEST_KEEP"] == nil { await share.end() }
            print("STATUS-AFTER-END \(share.status)")
            fflush(stdout)
            exit(0)
        }
        RunLoop.main.run()
    }
}
#endif
