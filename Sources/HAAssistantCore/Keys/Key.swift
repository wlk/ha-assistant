/// A physical key. Names in the config file refer to US-ANSI positions, so a shortcut stays on the
/// same key when the keyboard layout changes.
public struct Key: Hashable, Sendable {
    public enum Kind: Sendable {
        /// Prints a character, which depends on the active keyboard layout.
        case character
        /// F1 to F20. Safe to use without modifiers.
        case function
        /// Arrows, space, return and similar.
        case special
        case keypad
    }

    /// Name used in the config file.
    public let name: String
    /// Virtual key code, as reported by `NSEvent.keyCode`.
    public let code: UInt16
    /// Label for the US layout, used when the active layout offers nothing better.
    public let symbol: String
    public let kind: Kind

    public static func withCode(_ code: UInt16) -> Key? {
        byCode[code]
    }

    static func named(_ name: String) -> Key? {
        byName[aliases[name] ?? name]
    }

    private static let byCode = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
}
