import Testing
@testable import OrgizeCore

struct QuickMarkdownTests {
    func type(_ text: String, then add: String) -> String { QuickMarkdown.apply(old: text, new: text + add) }

    @Test func shortcutsAtLineStart() {
        #expect(type("-", then: " ") == "• ")
        #expect(type("Einkauf\n[]", then: " ") == "Einkauf\n☐ ")
        #expect(type("[x]", then: " ") == "☑ ")
        #expect(type("A ->", then: " ") == "A → ")
        #expect(type("Mitte - x", then: " ") == "Mitte - x ", "only at line start")
    }

    @Test func listsContinueAndEnd() {
        #expect(type("• Milch", then: "\n") == "• Milch\n• ")
        #expect(type("☑ fertig", then: "\n") == "☑ fertig\n☐ ")
        #expect(type("1. eins", then: "\n") == "1. eins\n2. ")
        #expect(type("• Milch\n• ", then: "\n") == "• Milch\n")
    }

    @Test func deletingIsLeftAlone() {
        #expect(QuickMarkdown.apply(old: "• a", new: "• ") == "• ")
    }
}
