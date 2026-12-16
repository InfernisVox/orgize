import AppKit
import OrgizeCore

/// Sends the shopping list to the clipboard or straight into Apple Notes.
@MainActor
enum NotesExport {
    static let noteTitle = "Einkaufsliste"

    /// Plain text + HTML, so pasting into Notes keeps headings and bullets.
    static func copy(_ items: [ShoppingItem]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ShoppingExport.text(items, title: noteTitle), forType: .string)
        pb.setString(ShoppingExport.html(items, title: noteTitle), forType: .html)
    }

    /// Creates the note "Einkaufsliste" in Apple Notes, or updates it if it already exists, and shows it.
    /// macOS asks once for permission to control Notes.
    static func sendToNotes(_ items: [ShoppingItem]) -> String? {
        let html = ShoppingExport.html(items, title: noteTitle)
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application "Notes"
            set theBody to "\(html)"
            set found to (notes whose name is "\(noteTitle)")
            if (count of found) > 0 then
                set n to item 1 of found
                set body of n to theBody
            else
                set n to make new note with properties {body:theBody}
            end if
            activate
            show n
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        if code == -1743 {
            return "Orgize darf Notizen nicht steuern. Erlauben unter Systemeinstellungen → Datenschutz & Sicherheit → Automation."
        }
        return error[NSAppleScript.errorMessage] as? String ?? "Notizen konnte nicht geöffnet werden."
    }
}
