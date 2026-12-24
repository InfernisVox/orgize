import Foundation

/// File names and addresses that come out of the data file. An imported file may have been made by someone else.
public enum SafeFile {
    /// The name, when it can only mean a file directly inside its folder ("..", "a/b" and hidden files cannot).
    public static func name(_ file: String) -> String? {
        guard !file.isEmpty, !file.hasPrefix("."), !file.contains("/"), !file.contains("\0"), file.utf8.count <= 255 else { return nil }
        return file
    }

    /// Files macOS would run instead of showing.
    static let runnable: Set<String> = [
        "app", "command", "tool", "sh", "zsh", "bash", "csh", "ksh", "fish", "py", "rb", "pl", "php", "js", "jar", "scpt", "scptd",
        "applescript", "workflow", "action", "shortcut", "terminal", "term", "pkg", "mpkg", "dmg", "iso", "mobileconfig", "prefpane",
        "inetloc", "webloc", "url", "fileloc", "ftploc", "afploc", "service", "plugin", "kext", "osax", "saver", "exe", "bat",
    ]
    /// Whether a double click only shows the file. Without an extension macOS may treat it as a program.
    public static func opensAsDocument(_ file: String) -> Bool {
        let ext = (file as NSString).pathExtension.lowercased()
        return !ext.isEmpty && !runnable.contains(ext)
    }

    /// A web page, never file:// or another app's scheme.
    public static func webURL(_ s: String?) -> URL? {
        guard let s, let u = URL(string: s), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http", u.host?.isEmpty == false else { return nil }
        return u
    }
}
