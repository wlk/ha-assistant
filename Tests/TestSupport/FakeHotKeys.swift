import HAAssistantCore

/// Stands in for Carbon: remembers registrations and lets a test press them.
@MainActor
public final class FakeHotKeys: HotKeyRegistering {
    private var actions: [KeyCombo: @MainActor () -> Void] = [:]
    public var refused: [KeyCombo: HotKeyError] = [:]

    public init() {}

    public var registered: Set<String> { Set(actions.keys.map(\.configString)) }

    public func register(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) throws(HotKeyError) {
        if let error = refused[combo] { throw error }
        actions = actions.merging([combo: action]) { _, new in new }
    }

    public func unregisterAll() {
        actions = [:]
    }

    public func press(_ keys: String) throws {
        actions[try KeyCombo(parsing: keys)]?()
    }
}
