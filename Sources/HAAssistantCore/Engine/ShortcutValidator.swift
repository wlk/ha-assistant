import Foundation

/// Why a shortcut cannot be used.
public enum ShortcutProblem: Error, Equatable {
    case missingKeys
    case invalidKeys(KeyComboError)
    case needsModifier
    case duplicateKeys(usedBy: String)
    case missingAction
    case invalidAction(String)
    case invalidEntity(String)
    case usedBySystem
    case registrationFailed

    public var message: String {
        switch self {
        case .missingKeys: "Record a shortcut."
        case .invalidKeys(let error): error.localizedDescription
        case .needsModifier: "Add ⌃ or ⌘. Otherwise this key would stop working for typing."
        case .duplicateKeys(let name): "“\(name)” already uses these keys."
        case .missingAction: "Choose an action, such as light.toggle."
        case .invalidAction(let text): HomeAssistantError.invalidAction(text).localizedDescription
        case .invalidEntity(let text): "“\(text)” is not an entity. Example: light.desk"
        case .usedBySystem: "macOS uses these keys itself. Choose others."
        case .registrationFailed: "macOS did not accept these keys. Choose others."
        }
    }
}

enum ShortcutValidator {
    /// Finds the first problem of each shortcut, keyed by position. Usable shortcuts are absent.
    static func problems(in shortcuts: [Shortcut]) -> [Int: ShortcutProblem] {
        var owners: [KeyCombo: String] = [:]
        var problems: [Int: ShortcutProblem] = [:]
        for (index, shortcut) in shortcuts.enumerated() {
            do throws(ShortcutProblem) {
                let combo = try check(shortcut)
                guard shortcut.isEnabled else { continue }
                if let owner = owners[combo] { throw .duplicateKeys(usedBy: owner) }
                owners[combo] = shortcut.title
            } catch {
                problems[index] = error
            }
        }
        return problems
    }

    /// Checks a shortcut on its own.
    /// - Returns: its keys.
    private static func check(_ shortcut: Shortcut) throws(ShortcutProblem) -> KeyCombo {
        let combo: KeyCombo
        do {
            combo = try KeyCombo(parsing: shortcut.keys)
        } catch {
            throw error == .empty ? .missingKeys : .invalidKeys(error)
        }
        guard combo.isUsableGlobally else { throw .needsModifier }
        guard !shortcut.action.allSatisfy(\.isWhitespace) else { throw .missingAction }
        guard ActionName(shortcut.action) != nil else { throw .invalidAction(shortcut.action) }
        if let entity = shortcut.entityIDs.first(where: { !EntityID.isValid($0) }) { throw .invalidEntity(entity) }
        return combo
    }
}
