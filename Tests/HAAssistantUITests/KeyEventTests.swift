import AppKit
import Carbon.HIToolbox
import HAAssistantCore
import Testing

@testable import HAAssistantUI

@Suite("Keyboard events")
struct KeyEventTests {
    @Test(
        "translates modifiers in both directions",
        arguments: [
            (Modifiers.control, NSEvent.ModifierFlags.control, controlKey),
            (.option, .option, optionKey), (.shift, .shift, shiftKey), (.command, .command, cmdKey),
            ([.control, .command], [.control, .command], controlKey | cmdKey), ([], [], 0),
        ] as [(Modifiers, NSEvent.ModifierFlags, Int)])
    func modifiers(modifiers: Modifiers, flags: NSEvent.ModifierFlags, carbon: Int) {
        #expect(Modifiers(flags) == modifiers)
        #expect(modifiers.eventFlags == flags)
        #expect(Int(modifiers.carbon) == carbon)
        #expect(Modifiers(carbon: carbon) == modifiers)
    }

    @Test("reads a combination from a key event, and ignores flags that are not shortcut modifiers")
    func readsEvent() throws {
        let flags: NSEvent.ModifierFlags = [.control, .option, .capsLock, .function, .numericPad]
        #expect(KeyCombo(try keyEvent(kVK_ANSI_L, flags))?.configString == "ctrl+opt+l")
        #expect(Modifiers([.command, .capsLock, .function, .numericPad]) == .command)
        #expect(KeyCombo(try keyEvent(kVK_CapsLock, [])) == nil)
    }

    @Test("menu items get the character macOS expects")
    func menuEquivalents() throws {
        func equivalent(_ keys: String) throws -> (String, NSEvent.ModifierFlags) {
            try KeyCombo(parsing: keys).menuKeyEquivalent
        }
        #expect(try equivalent("ctrl+f1") == (String(UnicodeScalar(NSF1FunctionKey)!), .control))
        #expect(try equivalent("f20") == (String(UnicodeScalar(NSF20FunctionKey)!), []))
        #expect(try equivalent("cmd+left") == (String(UnicodeScalar(NSLeftArrowFunctionKey)!), .command))
        #expect(try equivalent("cmd+space") == (" ", .command))
        #expect(try equivalent("cmd+keypad_5") == ("5", [.command, .numericPad]))
    }

    @Test("every key can be shown in a menu")
    func everyKeyHasEquivalent() {
        for key in Key.all {
            #expect(KeyCombo(key: key, modifiers: .command).menuKeyEquivalent.character.count == 1, "\(key.name)")
        }
    }

    @Test("every printing key has a label in the current layout")
    func layoutLabels() {
        for key in Key.all where key.kind == .character {
            #expect(KeyboardLayout.label(for: key)?.isEmpty == false, "\(key.name)")
        }
        #expect(Key.withCode(UInt16(kVK_F1)).flatMap(KeyboardLayout.label) == nil)
    }

    @Test("recognizes shortcuts macOS uses, unless they are switched off")
    func systemShortcuts() throws {
        func entry(code: Int, modifiers: Int, enabled: Bool) -> [String: Any] {
            [
                kHISymbolicHotKeyCode: code, kHISymbolicHotKeyModifiers: modifiers,
                kHISymbolicHotKeyEnabled: enabled,
            ]
        }
        let entries = [
            entry(code: kVK_Space, modifiers: cmdKey, enabled: true),
            entry(code: kVK_F11, modifiers: 0, enabled: false),
            // The Fn bit comes with every function key, but turns a letter into a Globe shortcut.
            entry(code: kVK_F5, modifiers: cmdKey | Int(kEventKeyModifierFnMask), enabled: true),
            entry(code: kVK_ANSI_F, modifiers: controlKey | Int(kEventKeyModifierFnMask), enabled: true),
        ]
        #expect(SystemShortcuts.contains(try KeyCombo(parsing: "cmd+f5"), in: entries))
        #expect(!SystemShortcuts.contains(try KeyCombo(parsing: "ctrl+f"), in: entries))
        #expect(SystemShortcuts.contains(try KeyCombo(parsing: "cmd+space"), in: entries))
        #expect(!SystemShortcuts.contains(try KeyCombo(parsing: "ctrl+space"), in: entries))
        #expect(!SystemShortcuts.contains(try KeyCombo(parsing: "cmd+l"), in: entries))
        #expect(!SystemShortcuts.contains(try KeyCombo(parsing: "f11"), in: entries))
        #expect(!SystemShortcuts.contains(try KeyCombo(parsing: "ctrl+opt+shift+cmd+f19")))
        #expect(!SystemShortcuts.current.isEmpty)
    }
}
