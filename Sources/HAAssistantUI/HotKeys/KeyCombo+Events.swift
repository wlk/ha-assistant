import AppKit
import Carbon.HIToolbox
import HAAssistantCore

extension Modifiers {
    private static let equivalents: [(modifier: Modifiers, flag: NSEvent.ModifierFlags, carbon: Int)] = [
        (.control, .control, controlKey),
        (.option, .option, optionKey),
        (.shift, .shift, shiftKey),
        (.command, .command, cmdKey),
    ]

    init(_ flags: NSEvent.ModifierFlags) {
        self.init(Self.equivalents.filter { flags.contains($0.flag) }.map(\.modifier))
    }

    init(carbon: Int) {
        self.init(Self.equivalents.filter { carbon & $0.carbon != 0 }.map(\.modifier))
    }

    var eventFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(Self.equivalents.filter { contains($0.modifier) }.map(\.flag))
    }

    var carbon: UInt32 {
        UInt32(Self.equivalents.filter { contains($0.modifier) }.reduce(0) { $0 | $1.carbon })
    }
}

extension KeyCombo {
    /// nil for keys that cannot be part of a shortcut, such as Caps Lock.
    init?(_ event: NSEvent) {
        guard let key = Key.withCode(event.keyCode) else { return nil }
        self.init(key: key, modifiers: Modifiers(event.modifierFlags))
    }

    /// Symbols with the key label of the current keyboard layout.
    var displayText: String {
        symbols(layoutLabel: KeyboardLayout.label)
    }

    /// Character and flags that make a menu item show and react to this combination.
    var menuKeyEquivalent: (character: String, flags: NSEvent.ModifierFlags) {
        let flags = modifiers.eventFlags
        switch key.kind {
        case .character: return ((KeyboardLayout.label(for: key) ?? key.symbol).lowercased(), flags)
        case .keypad: return (Self.menuCharacters[key.name] ?? key.symbol, flags.union(.numericPad))
        case .function, .special: return (Self.menuCharacters[key.name] ?? "", flags)
        }
    }

    private static let menuCharacters: [String: String] = {
        let functionKeys = (1...20).map { ("f\($0)", NSF1FunctionKey + $0 - 1) }
        let others = [
            ("space", 0x20), ("tab", NSTabCharacter), ("return", NSCarriageReturnCharacter), ("escape", 0x1B),
            ("delete", NSBackspaceCharacter), ("forward_delete", NSDeleteFunctionKey),
            ("left", NSLeftArrowFunctionKey), ("right", NSRightArrowFunctionKey), ("up", NSUpArrowFunctionKey),
            ("down", NSDownArrowFunctionKey), ("home", NSHomeFunctionKey), ("end", NSEndFunctionKey),
            ("page_up", NSPageUpFunctionKey), ("page_down", NSPageDownFunctionKey),
            ("keypad_enter", NSEnterCharacter), ("keypad_clear", NSClearLineFunctionKey),
        ]
        return Dictionary(
            uniqueKeysWithValues: (functionKeys + others).compactMap { name, code in
                UnicodeScalar(code).map { (name, String($0)) }
            })
    }()
}
