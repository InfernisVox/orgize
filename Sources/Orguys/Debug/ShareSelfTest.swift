#if DEBUG
import Foundation
import OrguysCore

/// `orguys --share-selftest http://127.0.0.1:8787` (debug builds only): runs a real „Gemeinsam kochen“
/// session against the local orgize-share dev server with sample data. Prints the link, waits for
/// friends' ticks, sends one tick and a servings change itself, prints the result and ends the session.
@MainActor
enum ShareSelfTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--share-selftest"), args.count > i + 1 else { return }
        let store = AppStore(sample: true)
        store.updateShare { $0.serverURL = args[i + 1]; $0.displayName = "orguys-Test" }
        store.setNetwork(.cookShare, true)
        store.structureRecipes() // step ↔ ingredient links, like the app does at launch
        let share = CookShareSession(store: store)
        guard let recipe = store.data.recipes.first(where: { !$0.steps.isEmpty }) else { print("no recipe"); exit(1) }
        Task { @MainActor in
            let check = await ShareHTTP.check(server: store.data.share.server!)
            print("CHECK \(check.ok) \(check.message)")
            if ProcessInfo.processInfo.environment["SELFTEST_CHECK_ONLY"] != nil { fflush(stdout); exit(0) }
            await share.start(recipe: recipe, servings: recipe.servings)
            print("STATUS \(share.status)")
            print("LINK \(share.link?.absoluteString ?? "-")")
            print("PIN \(share.pin ?? "-")")
            fflush(stdout)
            guard share.status == .live else { exit(2) }
            let wait = Double(ProcessInfo.processInfo.environment["SELFTEST_WAIT"] ?? "12") ?? 12
            try? await Task.sleep(for: .seconds(wait))
            let r = store.recipe(recipe.id)!
            print("STEPS \(r.steps.map { $0.done ? "x" : "-" }.joined())")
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
