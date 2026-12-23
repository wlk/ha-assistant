/// Why a key combination could not be reserved.
public enum HotKeyError: Error, Equatable, Sendable {
    /// macOS uses the keys itself, for example ⌘Space. Their presses never reach an app.
    case usedBySystem
    /// Carbon returned an error.
    case rejected(status: Int32)
}

/// Registers system-wide key combinations.
@MainActor
public protocol HotKeyRegistering: AnyObject {
    func register(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) throws(HotKeyError)
    func unregisterAll()
}
