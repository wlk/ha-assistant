import Foundation

public enum KeyComboError: Error, Equatable, Sendable {
    case empty
    case missingKey
    case unknownKey(String)
    case unknownModifier(String)
}

extension KeyComboError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .empty: "No keys set."
        case .missingKey: "The key is missing after the modifiers."
        case .unknownKey(let name): "Unknown key “\(name)”."
        case .unknownModifier(let name): "Unknown modifier “\(name)”. Use ctrl, opt, shift or cmd."
        }
    }
}

/// A key plus modifiers, written in the config file as `ctrl+opt+l`.
public struct KeyCombo: Hashable, Sendable {
    public let key: Key
    public let modifiers: Modifiers

    public init(key: Key, modifiers: Modifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    public init(parsing text: String) throws(KeyComboError) {
        let words = text.split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard words != [""] else { throw .empty }
        guard let keyName = words.last, !keyName.isEmpty, Modifiers(word: keyName) == nil else {
            throw .missingKey
        }

        var modifiers: Modifiers = []
        for word in words.dropLast() {
            guard let modifier = Modifiers(word: word) else { throw .unknownModifier(word) }
            modifiers.formUnion(modifier)
        }
        guard let key = Key.named(keyName) else { throw .unknownKey(keyName) }
        self.init(key: key, modifiers: modifiers)
    }

    /// Canonical text for the config file.
    public var configString: String {
        (modifiers.names + [key.name]).joined(separator: "+")
    }

    /// Text for people, for example `⌃⌥L`.
    /// - Parameter layoutLabel: the label the active keyboard layout gives a key, if it has one.
    public func symbols(layoutLabel: (Key) -> String? = { _ in nil }) -> String {
        modifiers.symbols + (layoutLabel(key).map(Self.capitalized) ?? key.symbol)
    }

    /// Keycaps show capitals. A few letters have none, such as ß, which would become "SS".
    private static func capitalized(_ label: String) -> String {
        let capital = label.uppercased()
        return capital.count == label.count ? capital : label
    }

    /// A global shortcut takes the key away from every app. Without ⌃ or ⌘ that would block normal
    /// typing, except on function keys. ⌥ is not enough: it types letters, such as ł on a Polish layout.
    public var isUsableGlobally: Bool {
        key.kind == .function || !modifiers.isDisjoint(with: [.control, .command])
    }
}
