import AppKit
import OrguysCore

/// What Music or Spotify is playing. Listens to the players' own system notifications (no permission needed);
/// the controls and the first read use Apple Events, which macOS asks about once per player.
/// Players that are not running are never launched.
@MainActor
@Observable
final class NowPlaying {
    static let shared = NowPlaying()

    struct Track: Equatable {
        var title: String
        var artist: String
        var playing: Bool
        var player: Player
    }
    enum Player: String { case music = "Music", spotify = "Spotify"
        var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
        var symbol: String { self == .music ? "music.note" : "dot.radiowaves.left.and.right" }
    }

    private(set) var track: Track?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        let dnc = DistributedNotificationCenter.default()
        for (name, player) in [("com.apple.Music.playerInfo", Player.music), ("com.spotify.client.PlaybackStateChanged", .spotify)] {
            observers.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { note in
                let info = note.userInfo ?? [:]
                let state = info["Player State"] as? String ?? ""
                let title = info["Name"] as? String ?? ""
                let artist = info["Artist"] as? String ?? ""
                MainActor.assumeIsolated {
                    NowPlaying.shared.update(state == "Stopped" || title.isEmpty ? nil
                        : Track(title: title, artist: artist, playing: state == "Playing", player: player))
                }
            })
        }
        refresh()
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        started = false
        track = nil
    }

    private func update(_ t: Track?) {
        // A pause in one player must not hide what plays in the other.
        if t == nil, let cur = track, cur.playing { return }
        track = t
    }

    /// Reads the current track once from a running player (Apple Events).
    func refresh() {
        for p in [Player.spotify, .music] where running(p) {
            let script = """
            tell application "\(p.rawValue)"
              if player state is stopped then return ""
              return (name of current track) & "\\n" & (artist of current track) & "\\n" & (player state as string)
            end tell
            """
            guard let out = run(script), !out.isEmpty else { continue }
            let parts = out.components(separatedBy: "\n")
            track = Track(title: parts[0], artist: parts.count > 1 ? parts[1] : "",
                          playing: parts.count > 2 && parts[2] == "playing", player: p)
            return
        }
    }

    /// For previews only.
    func previewSet(_ t: Track?) { track = t }

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    private func send(_ command: String) {
        guard let p = track?.player, running(p) else { return }
        _ = run("tell application \"\(p.rawValue)\" to \(command)")
        if command == "playpause" { track?.playing.toggle() }
    }

    private func running(_ p: Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).isEmpty
    }

    private func run(_ source: String) -> String? {
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
    }
}
