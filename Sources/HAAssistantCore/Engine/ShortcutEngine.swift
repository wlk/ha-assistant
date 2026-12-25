/// Why no hot key may fire for a while.
public enum PauseReason: Hashable, Sendable {
    /// The menu is open and handles the same keys itself.
    case menu
    /// The user is recording keys. Pressing a combination in use must not run its action.
    case recording
}

/// Keeps the system's hot keys in step with the configured shortcuts.
@MainActor
final class ShortcutEngine {
    /// Shortcuts that cannot be used, keyed by position.
    var problems: [Int: ShortcutProblem] {
        invalid.merging(refused) { invalid, _ in invalid }
    }

    private let hotKeys: any HotKeyRegistering
    private let onTrigger: @MainActor (Shortcut) -> Void
    private var shortcuts: [Shortcut] = []
    private var invalid: [Int: ShortcutProblem] = [:]
    private var combos: [Int: KeyCombo] = [:]
    private var refused: [Int: ShortcutProblem] = [:]
    private var pauseReasons: Set<PauseReason> = []

    init(hotKeys: any HotKeyRegistering, onTrigger: @escaping @MainActor (Shortcut) -> Void) {
        self.hotKeys = hotKeys
        self.onTrigger = onTrigger
    }

    /// Replaces all shortcuts. Those with a problem are skipped, the others keep working.
    func apply(_ shortcuts: [Shortcut]) {
        self.shortcuts = shortcuts
        let validated = ShortcutValidator.validate(shortcuts)
        invalid = validated.problems
        combos = validated.combos
        refused = [:]
        refresh()
    }

    func pause(for reason: PauseReason) {
        pauseReasons.insert(reason)
        refresh()
    }

    func resume(from reason: PauseReason) {
        pauseReasons.remove(reason)
        refresh()
    }

    /// Registers everything anew. Keys that were refused before get another chance, because whatever
    /// held them may be gone.
    private func refresh() {
        hotKeys.unregisterAll()
        guard pauseReasons.isEmpty else { return }

        refused = [:]
        // Only enabled, usable shortcuts have a parsed combo. The rest are skipped here.
        for (index, shortcut) in shortcuts.enumerated() {
            guard let combo = combos[index] else { continue }
            if let problem = register(shortcut, combo: combo) { refused[index] = problem }
        }
    }

    private func register(_ shortcut: Shortcut, combo: KeyCombo) -> ShortcutProblem? {
        do throws(HotKeyError) {
            try hotKeys.register(combo) { [onTrigger] in onTrigger(shortcut) }
            return nil
        } catch {
            Log.app.error("\(shortcut.keys, privacy: .public): \(String(describing: error), privacy: .public)")
            return error == .usedBySystem ? .usedBySystem : .registrationFailed
        }
    }
}
