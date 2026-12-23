import Carbon.HIToolbox

extension Key {
    public static let all: [Key] = characters + functions + specials + keypad

    /// Spellings accepted in the config file besides the canonical name.
    static let aliases: [String: String] = [
        "-": "minus", "=": "equal", "[": "left_bracket", "]": "right_bracket", "\\": "backslash",
        ";": "semicolon", "'": "quote", ",": "comma", ".": "period", "/": "slash", "`": "grave",
        "esc": "escape", "enter": "return", "backspace": "delete",
    ]

    private static let characters: [Key] = [
        ("a", kVK_ANSI_A, "A"), ("b", kVK_ANSI_B, "B"), ("c", kVK_ANSI_C, "C"), ("d", kVK_ANSI_D, "D"),
        ("e", kVK_ANSI_E, "E"), ("f", kVK_ANSI_F, "F"), ("g", kVK_ANSI_G, "G"), ("h", kVK_ANSI_H, "H"),
        ("i", kVK_ANSI_I, "I"), ("j", kVK_ANSI_J, "J"), ("k", kVK_ANSI_K, "K"), ("l", kVK_ANSI_L, "L"),
        ("m", kVK_ANSI_M, "M"), ("n", kVK_ANSI_N, "N"), ("o", kVK_ANSI_O, "O"), ("p", kVK_ANSI_P, "P"),
        ("q", kVK_ANSI_Q, "Q"), ("r", kVK_ANSI_R, "R"), ("s", kVK_ANSI_S, "S"), ("t", kVK_ANSI_T, "T"),
        ("u", kVK_ANSI_U, "U"), ("v", kVK_ANSI_V, "V"), ("w", kVK_ANSI_W, "W"), ("x", kVK_ANSI_X, "X"),
        ("y", kVK_ANSI_Y, "Y"), ("z", kVK_ANSI_Z, "Z"),
        ("0", kVK_ANSI_0, "0"), ("1", kVK_ANSI_1, "1"), ("2", kVK_ANSI_2, "2"), ("3", kVK_ANSI_3, "3"),
        ("4", kVK_ANSI_4, "4"), ("5", kVK_ANSI_5, "5"), ("6", kVK_ANSI_6, "6"), ("7", kVK_ANSI_7, "7"),
        ("8", kVK_ANSI_8, "8"), ("9", kVK_ANSI_9, "9"),
        ("minus", kVK_ANSI_Minus, "-"), ("equal", kVK_ANSI_Equal, "="),
        ("left_bracket", kVK_ANSI_LeftBracket, "["), ("right_bracket", kVK_ANSI_RightBracket, "]"),
        ("backslash", kVK_ANSI_Backslash, "\\"), ("semicolon", kVK_ANSI_Semicolon, ";"),
        ("quote", kVK_ANSI_Quote, "'"), ("comma", kVK_ANSI_Comma, ","), ("period", kVK_ANSI_Period, "."),
        ("slash", kVK_ANSI_Slash, "/"), ("grave", kVK_ANSI_Grave, "`"), ("section", kVK_ISO_Section, "§"),
    ].map { Key(name: $0.0, code: UInt16($0.1), symbol: $0.2, kind: .character) }

    private static let functions: [Key] = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].enumerated().map { index, code in
        Key(name: "f\(index + 1)", code: UInt16(code), symbol: "F\(index + 1)", kind: .function)
    }

    private static let specials: [Key] = [
        ("space", kVK_Space, "Space"), ("tab", kVK_Tab, "⇥"), ("return", kVK_Return, "↩"),
        ("escape", kVK_Escape, "⎋"), ("delete", kVK_Delete, "⌫"), ("forward_delete", kVK_ForwardDelete, "⌦"),
        ("left", kVK_LeftArrow, "←"), ("right", kVK_RightArrow, "→"), ("up", kVK_UpArrow, "↑"),
        ("down", kVK_DownArrow, "↓"), ("home", kVK_Home, "↖"), ("end", kVK_End, "↘"),
        ("page_up", kVK_PageUp, "⇞"), ("page_down", kVK_PageDown, "⇟"),
    ].map { Key(name: $0.0, code: UInt16($0.1), symbol: $0.2, kind: .special) }

    private static let keypad: [Key] = [
        ("keypad_0", kVK_ANSI_Keypad0, "0"), ("keypad_1", kVK_ANSI_Keypad1, "1"),
        ("keypad_2", kVK_ANSI_Keypad2, "2"), ("keypad_3", kVK_ANSI_Keypad3, "3"),
        ("keypad_4", kVK_ANSI_Keypad4, "4"), ("keypad_5", kVK_ANSI_Keypad5, "5"),
        ("keypad_6", kVK_ANSI_Keypad6, "6"), ("keypad_7", kVK_ANSI_Keypad7, "7"),
        ("keypad_8", kVK_ANSI_Keypad8, "8"), ("keypad_9", kVK_ANSI_Keypad9, "9"),
        ("keypad_decimal", kVK_ANSI_KeypadDecimal, "."), ("keypad_plus", kVK_ANSI_KeypadPlus, "+"),
        ("keypad_minus", kVK_ANSI_KeypadMinus, "-"), ("keypad_multiply", kVK_ANSI_KeypadMultiply, "*"),
        ("keypad_divide", kVK_ANSI_KeypadDivide, "/"), ("keypad_equals", kVK_ANSI_KeypadEquals, "="),
        ("keypad_enter", kVK_ANSI_KeypadEnter, "⌤"), ("keypad_clear", kVK_ANSI_KeypadClear, "⌧"),
    ].map { Key(name: $0.0, code: UInt16($0.1), symbol: $0.2, kind: .keypad) }
}
