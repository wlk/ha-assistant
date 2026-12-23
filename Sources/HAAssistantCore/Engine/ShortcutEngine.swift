/// Keeps the system's hot keys in step with the configured shortcuts.
@MainActor
public final class ShortcutEngine {
    public enum PauseReason: Hashable, Sendable {
        /// The menu is open and handles the same keys itself.
        case menu
        /// The user is recording keys. Pressing a combination in use must not run its action.
        case recording
    }

    /// Shortcuts that cannot be used, keyed by position.
    public var problems: [Int: ShortcutProblem] {
        invalid.merging(refused) { invalid, _ in invalid }
    }

    private let hotKeys: any HotKeyRegistering
    private let onTrigger: @MainActor (Shortcut) -> Void
    private var shortcuts: [Shortcut] = []
    private var invalid: [Int: ShortcutProblem] = [:]
    private var refused: [Int: ShortcutProblem] = [:]
    private var pauseReasons: Set<PauseReason> = []

    public init(hotKeys: any HotKeyRegistering, onTrigger: @escaping @MainActor (Shortcut) -> Void) {
        self.hotKeys = hotKeys
        self.onTrigger = onTrigger
    }

    /// Replaces all shortcuts. Those with a problem are skipped, the others keep working.
    public func apply(_ shortcuts: [Shortcut]) {
        self.shortcuts = shortcuts
        invalid = ShortcutValidator.problems(in: shortcuts)
        refused = [:]
        refresh()
    }

    public func pause(for reason: PauseReason) {
        pauseReasons.insert(reason)
        refresh()
    }

    public func resume(from reason: PauseReason) {
        pauseReasons.remove(reason)
        refresh()
    }

    /// Registers everything anew. Keys that were refused before get another chance, because whatever
    /// held them may be gone.
    private func refresh() {
        hotKeys.unregisterAll()
        guard pauseReasons.isEmpty else { return }

        let usable = shortcuts.enumerated().filter { $0.element.isEnabled && invalid[$0.offset] == nil }
        refused = usable.reduce(into: [:]) { refused, entry in
            refused[entry.offset] = register(entry.element)
        }
    }

    private func register(_ shortcut: Shortcut) -> ShortcutProblem? {
        do throws(HotKeyError) {
            guard let combo = try? KeyCombo(parsing: shortcut.keys) else { return nil }
            try hotKeys.register(combo) { [onTrigger] in onTrigger(shortcut) }
            return nil
        } catch {
            Log.app.error("\(shortcut.keys, privacy: .public): \(String(describing: error), privacy: .public)")
            return error == .usedBySystem ? .usedBySystem : .registrationFailed
        }
    }
}
