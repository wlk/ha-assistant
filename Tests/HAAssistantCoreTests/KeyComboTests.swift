import Testing

@testable import HAAssistantCore

@Suite("Key combinations")
struct KeyComboTests {
    @Test(
        "accepts other names and symbols, any case, any order and spaces",
        arguments: [
            (" CONTROL + Alt + L ", "ctrl+opt+l"), ("option+control+l", "ctrl+opt+l"), ("⌃+⌥+l", "ctrl+opt+l"),
            ("command+⇧+k", "shift+cmd+k"), ("⌘+k", "cmd+k"), ("CMD+K", "cmd+k"),
            ("cmd+-", "cmd+minus"), ("cmd+=", "cmd+equal"), ("cmd+[", "cmd+left_bracket"),
            ("cmd+]", "cmd+right_bracket"), ("cmd+\\", "cmd+backslash"), ("cmd+;", "cmd+semicolon"),
            ("cmd+'", "cmd+quote"), ("cmd+,", "cmd+comma"), ("cmd+.", "cmd+period"),
            ("cmd+/", "cmd+slash"), ("cmd+`", "cmd+grave"), ("cmd+esc", "cmd+escape"),
            ("cmd+enter", "cmd+return"), ("cmd+backspace", "cmd+delete"),
        ])
    func parsesAliases(text: String, canonical: String) throws {
        #expect(try KeyCombo(parsing: text).configString == canonical)
    }

    @Test(
        "rejects malformed text with a specific reason",
        arguments: [
            ("", KeyComboError.empty),
            ("   ", .empty),
            ("ctrl+", .missingKey),
            ("ctrl+opt", .missingKey),
            ("cmd++", .missingKey),
            ("ctrl+nope", .unknownKey("nope")),
            ("hyper+l", .unknownModifier("hyper")),
            ("a+b", .unknownModifier("a")),
        ])
    func rejectsMalformed(text: String, expected: KeyComboError) {
        #expect(throws: expected) { try KeyCombo(parsing: text) }
    }

    @Test("every known key survives a round trip through its config text and through its code")
    func roundTripsEveryKey() throws {
        for key in Key.all {
            let combo = KeyCombo(key: key, modifiers: [.command, .control])
            #expect(try KeyCombo(parsing: combo.configString) == combo, "\(key.name)")
            #expect(Key.withCode(key.code) == key, "\(key.name)")
        }
    }

    @Test("looks keys up by code")
    func findsKeyByCode() {
        #expect(Key.withCode(37)?.name == "l")
        #expect(Key.withCode(122)?.name == "f1")
        #expect(Key.withCode(9999) == nil)
    }

    @Test("shows modifiers in the order macOS uses")
    func symbolsFollowSystemOrder() throws {
        #expect(try KeyCombo(parsing: "cmd+shift+opt+ctrl+l").symbols() == "⌃⌥⇧⌘L")
        #expect(try KeyCombo(parsing: "f5").symbols() == "F5")
        #expect(try KeyCombo(parsing: "cmd+left").symbols() == "⌘←")
    }

    @Test("shows the label of the active keyboard layout when one is given")
    func symbolsUseLayoutLabel() throws {
        let combo = try KeyCombo(parsing: "cmd+q")
        #expect(combo.symbols { $0.name == "q" ? "a" : nil } == "⌘A")
        #expect(combo.symbols { _ in nil } == "⌘Q")
        // Uppercase ß would be two letters.
        #expect(combo.symbols { _ in "ß" } == "⌘ß")
    }

    @Test(
        "only combinations that do not swallow normal typing are usable globally",
        arguments: [
            ("l", false), ("shift+l", false), ("space", false), ("keypad_5", false), ("shift+left", false),
            // Option types letters on many layouts, such as "ł" in Polish and "@" in German.
            ("opt+l", false), ("opt+shift+l", false), ("opt+left", false),
            ("ctrl+l", true), ("cmd+l", true), ("ctrl+opt+l", true), ("cmd+shift+l", true),
            ("f5", true), ("shift+f5", true), ("opt+f5", true),
        ])
    func detectsTypingHazard(text: String, isUsable: Bool) throws {
        #expect(try KeyCombo(parsing: text).isUsableGlobally == isUsable)
    }
}
