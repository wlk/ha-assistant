import Testing

@testable import HAAssistantCore

@Suite("Key combinations")
struct KeyComboTests {
    @Test("parses modifiers and key")
    func parsesCanonicalForm() throws {
        let combo = try KeyCombo(parsing: "ctrl+opt+shift+cmd+l")
        #expect(combo.key.name == "l")
        #expect(combo.modifiers == [.control, .option, .shift, .command])
    }

    @Test(
        "accepts aliases, any case, any order and spaces",
        arguments: [
            "ctrl+opt+l", "Control + Alt + L", "option+control+l", "⌃+⌥+l", " CTRL+OPTION+L ",
        ])
    func parsesAliases(text: String) throws {
        let combo = try KeyCombo(parsing: text)
        #expect(combo.configString == "ctrl+opt+l")
    }

    @Test("accepts command and shift aliases", arguments: ["cmd+shift+k", "command+⇧+k", "⌘+shift+K"])
    func parsesCommandAliases(text: String) throws {
        #expect(try KeyCombo(parsing: text).configString == "shift+cmd+k")
    }

    @Test(
        "accepts punctuation characters as key names",
        arguments: [
            ("cmd+-", "cmd+minus"), ("cmd+=", "cmd+equal"), ("cmd+[", "cmd+left_bracket"),
            ("cmd+]", "cmd+right_bracket"), ("cmd+\\", "cmd+backslash"), ("cmd+;", "cmd+semicolon"),
            ("cmd+'", "cmd+quote"), ("cmd+,", "cmd+comma"), ("cmd+.", "cmd+period"),
            ("cmd+/", "cmd+slash"), ("cmd+`", "cmd+grave"), ("cmd+esc", "cmd+escape"),
            ("cmd+enter", "cmd+return"), ("cmd+backspace", "cmd+delete"),
        ])
    func parsesKeyAliases(text: String, canonical: String) throws {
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

    @Test("every known key survives a round trip through its config text")
    func roundTripsEveryKey() throws {
        for key in Key.all {
            let combo = KeyCombo(key: key, modifiers: [.command, .control])
            #expect(try KeyCombo(parsing: combo.configString) == combo, "\(key.name)")
        }
    }

    @Test("key names and key codes are unique")
    func keyTableIsUnambiguous() {
        #expect(Set(Key.all.map(\.name)).count == Key.all.count)
        #expect(Set(Key.all.map(\.code)).count == Key.all.count)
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
            ("l", false), ("shift+l", false), ("space", false), ("shift+left", false),
            // Option types letters on many layouts, such as "ł" in Polish and "@" in German.
            ("opt+l", false), ("opt+shift+l", false), ("opt+left", false),
            ("ctrl+l", true), ("cmd+l", true), ("ctrl+opt+l", true), ("cmd+shift+l", true),
            ("f5", true), ("shift+f5", true), ("opt+f5", true),
        ])
    func detectsTypingHazard(text: String, isUsable: Bool) throws {
        #expect(try KeyCombo(parsing: text).isUsableGlobally == isUsable)
    }
}
