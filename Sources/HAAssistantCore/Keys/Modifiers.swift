/// Modifier keys of a shortcut. Declared in the order macOS shows them: ⌃⌥⇧⌘.
public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let control = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let shift = Modifiers(rawValue: 1 << 2)
    public static let command = Modifiers(rawValue: 1 << 3)
}

extension Modifiers {
    private struct Spelling {
        let modifier: Modifiers
        let name: String
        let symbol: String
        let aliases: Set<String>
    }

    private static let spellings = [
        Spelling(modifier: .control, name: "ctrl", symbol: "⌃", aliases: ["control"]),
        Spelling(modifier: .option, name: "opt", symbol: "⌥", aliases: ["option", "alt"]),
        Spelling(modifier: .shift, name: "shift", symbol: "⇧", aliases: []),
        Spelling(modifier: .command, name: "cmd", symbol: "⌘", aliases: ["command"]),
    ]

    /// Reads one lowercase word such as `ctrl`, `alt` or `⌘`.
    init?(word: String) {
        let match = Self.spellings.first {
            word == $0.name || word == $0.symbol || $0.aliases.contains(word)
        }
        guard let match else { return nil }
        self = match.modifier
    }

    /// Words used in the config file, for example `["ctrl", "opt"]`.
    var names: [String] {
        Self.spellings.filter { contains($0.modifier) }.map(\.name)
    }

    /// Symbols shown in menus, for example `⌃⌥`.
    public var symbols: String {
        Self.spellings.filter { contains($0.modifier) }.map(\.symbol).joined()
    }
}
