import AppKit
import OrguysCore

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

    /// Apple Notes' own id of the note we filled last time. Looking it up by name alone could hit an old or
    /// trashed note with the same title, and the visible one kept showing things that were already bought.
    private static let noteIDKey = "shoppingNoteID"
    static var hasNote: Bool { UserDefaults.standard.string(forKey: noteIDKey) != nil }

    /// Creates the note "Einkaufsliste" in Apple Notes, or replaces its content, and shows it. Only open items are
    /// written, so everything ticked off since the last time disappears from the note.
    /// macOS asks once for permission to control Notes.
    static func sendToNotes(_ items: [ShoppingItem]) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: script(items, savedID: UserDefaults.standard.string(forKey: noteIDKey) ?? ""))?
            .executeAndReturnError(&error)
        if error == nil, let id = result?.stringValue, !id.isEmpty { UserDefaults.standard.set(id, forKey: noteIDKey) }
        guard let error else { return nil }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        if code == -1743 {
            return "orguys darf Notizen nicht steuern. Erlauben unter Systemeinstellungen → Datenschutz & Sicherheit → Automation."
        }
        return error[NSAppleScript.errorMessage] as? String ?? "Notizen konnte nicht geöffnet werden."
    }

    static func script(_ items: [ShoppingItem], savedID: String) -> String {
        func quoted(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        return """
        tell application "Notes"
            set theBody to "\(quoted(ShoppingExport.html(items, title: noteTitle)))"
            set trashNames to {"Recently Deleted", "Zuletzt gelöscht"}
            set n to missing value
            set savedID to "\(quoted(savedID))"
            if savedID is not "" then
                try
                    set candidate to note id savedID
                    if (name of container of candidate) is not in trashNames then set n to candidate
                end try
            end if
            if n is missing value then
                repeat with candidate in (get notes whose name is "\(noteTitle)")
                    try
                        if (name of container of candidate) is not in trashNames then
                            set n to contents of candidate
                            exit repeat
                        end if
                    end try
                end repeat
            end if
            if n is missing value then
                set n to make new note with properties {body:theBody}
            else
                set body of n to theBody
            end if
            activate
            show n
            return id of n
        end tell
        """
    }
}
