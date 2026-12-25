/// A shortcut as it was last seen. The config file can be edited at any time, so a position alone may belong
/// to a different shortcut by now.
public struct ShortcutReference: Equatable, Sendable {
    public let index: Int
    public let shortcut: Shortcut

    public init(index: Int, shortcut: Shortcut) {
        self.index = index
        self.shortcut = shortcut
    }
}

/// Edits to the shortcut list. If the shortcut was changed or removed in the meantime, nothing happens.
extension AppConfig {
    public func reference(at index: Int) -> ShortcutReference? {
        shortcuts.indices.contains(index) ? ShortcutReference(index: index, shortcut: shortcuts[index]) : nil
    }

    /// Where the shortcut is now. Its old position wins if there are several equal ones.
    public func index(of reference: ShortcutReference) -> Int? {
        self.reference(at: reference.index) == reference
            ? reference.index : shortcuts.firstIndex(of: reference.shortcut)
    }

    public func addingShortcut(_ shortcut: Shortcut = Shortcut()) -> AppConfig {
        setting(\.shortcuts, to: shortcuts + [shortcut])
    }

    public func removing(_ reference: ShortcutReference) -> AppConfig {
        guard let position = index(of: reference) else { return self }
        var copy = shortcuts
        copy.remove(at: position)
        return setting(\.shortcuts, to: copy)
    }

    public func replacing(_ reference: ShortcutReference, with shortcut: Shortcut) -> AppConfig {
        guard let position = index(of: reference) else { return self }
        var copy = shortcuts
        copy[position] = shortcut
        return setting(\.shortcuts, to: copy)
    }
}
