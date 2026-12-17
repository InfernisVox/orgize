import Foundation
import Testing
@testable import OrgizeCore

@Suite(.serialized)
struct NetworkPolicyTests {
    private func decode(_ json: String) throws -> AppData {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(AppData.self, from: Data(json.utf8))
    }

    @Test func everythingIsOffByDefault() {
        let s = NetworkSettings()
        for f in NetworkFeature.allCases { #expect(s[f] == false) }
        #expect(!s.anyAllowed)
        #expect(!AppData().network.anyAllowed)
    }

    @Test func gateFollowsTheSettings() throws {
        var s = NetworkSettings()
        NetworkPolicy.update(s)
        #expect(throws: NetworkPolicy.Blocked.self) { try NetworkPolicy.check(.recipeImport) }
        s[.recipeImport] = true
        NetworkPolicy.update(s)
        try NetworkPolicy.check(.recipeImport)
        #expect(!NetworkPolicy.allows(.googleCalendar))
        #expect(!NetworkPolicy.allows(.cookShare))
        NetworkPolicy.update(NetworkSettings())
    }

    /// A data file as written before the switch existed (no "network" key).
    private func legacy(_ change: (inout AppData) -> Void) throws -> AppData {
        var a = AppData()
        change(&a)
        var obj = try JSONSerialization.jsonObject(with: DataFile.encode(a)) as! [String: Any]
        obj["network"] = nil
        return try decode(String(decoding: try JSONSerialization.data(withJSONObject: obj), as: UTF8.self))
    }

    @Test func olderFilesKeepWhatWasSetUp() throws {
        let connected = try legacy { $0.calendar.isConnected = true; $0.share.serverURL = "orgize-share.vercel.app" }
        #expect(connected.network.googleCalendar)
        #expect(connected.network.cookShare)
        #expect(!connected.network.recipeImport)

        let fresh = try legacy { _ in }
        #expect(!fresh.network.anyAllowed)
    }

    @Test func savedChoiceWinsOverMigration() throws {
        var a = AppData()
        a.calendar.isConnected = true
        var obj = try JSONSerialization.jsonObject(with: DataFile.encode(a)) as! [String: Any]
        obj["network"] = ["googleCalendar": false, "recipeImport": true]
        let d = try decode(String(decoding: try JSONSerialization.data(withJSONObject: obj), as: UTF8.self))
        #expect(!d.network.googleCalendar)
        #expect(d.network.recipeImport)
        #expect(!d.network.cookShare)
    }

    @Test func roundTrips() throws {
        var a = AppData()
        a.network.cookShare = true
        let back = try decode(String(decoding: try DataFile.encode(a), as: UTF8.self))
        #expect(back.network == a.network)
    }
}
