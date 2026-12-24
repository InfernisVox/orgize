import Foundation
import OrguysCore

/// `orguys --archive-test <folder>` (only with ORGIZE_DATA_DIR): exports the data, reads it back and tries every other
/// .zip in the folder, which should all be refused or harmless. Prints the results and exits.
enum ArchiveSelfTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--archive-test"), args.count > i + 1, ProcessInfo.processInfo.environment["ORGIZE_DATA_DIR"] != nil else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        guard let data = DataFile.load() else { print("CHECK no data"); exit(1) }
        do {
            let zip = dir.appendingPathComponent("export.zip")
            try DataArchive.export(data, to: zip)
            let back = try DataArchive.read(zip)
            print("CHECK Export und Import:", back.tasks == data.tasks && back.recipes == data.recipes && back.notes == data.notes)
            try FileManager.default.removeItem(at: zip)
        } catch { print("CHECK Export und Import: \(error.localizedDescription)") }
        for f in ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) where f.pathExtension == "zip" {
            do { print("CHECK \(f.lastPathComponent): gelesen, \(try DataArchive.read(f).tasks.count) Aufgaben") } catch { print("CHECK \(f.lastPathComponent): abgelehnt, \(error.localizedDescription)") }
        }
        exit(0)
    }
}
