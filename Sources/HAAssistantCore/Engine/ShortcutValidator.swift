/// Why a shortcut cannot be used.
public enum ShortcutProblem: Equatable, Sendable {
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
        case .invalidKeys(let error): error.errorDescription ?? "The keys are not valid."
        case .needsModifier: "Add ⌃ or ⌘. Otherwise this key would stop working for typing."
        case .duplicateKeys(let name): "“\(name)” already uses these keys."
        case .missingAction: "Choose an action, such as light.toggle."
        case .invalidAction(let text):
            HomeAssistantError.invalidAction(text).errorDescription ?? "The action is not valid."
        case .invalidEntity(let text):
            HomeAssistantError.invalidEntity(text).errorDescription ?? "The entity is not valid."
        case .usedBySystem: "macOS uses these keys itself. Choose others."
        case .registrationFailed: "macOS did not accept these keys. Choose others."
        }
    }
}

public enum ShortcutValidator {
    /// Finds the first problem of each shortcut, keyed by position. Usable shortcuts are absent.
    public static func problems(in shortcuts: [Shortcut]) -> [Int: ShortcutProblem] {
        var owners: [KeyCombo: String] = [:]
        var problems: [Int: ShortcutProblem] = [:]
        for (index, shortcut) in shortcuts.enumerated() {
            switch check(shortcut) {
            case .failure(let problem):
                problems[index] = problem.reason
            case .success(let combo) where shortcut.isEnabled:
                if let owner = owners[combo] {
                    problems[index] = .duplicateKeys(usedBy: owner)
                } else {
                    owners[combo] = shortcut.title
                }
            case .success:
                break
            }
        }
        return problems
    }

    private struct Rejection: Error {
        let reason: ShortcutProblem
    }

    private static func check(_ shortcut: Shortcut) -> Result<KeyCombo, Rejection> {
        let combo: KeyCombo
        do {
            combo = try KeyCombo(parsing: shortcut.keys)
        } catch {
            return .failure(Rejection(reason: error == .empty ? .missingKeys : .invalidKeys(error)))
        }
        guard combo.isUsableGlobally else { return .failure(Rejection(reason: .needsModifier)) }
        guard !shortcut.action.allSatisfy(\.isWhitespace) else {
            return .failure(Rejection(reason: .missingAction))
        }
        guard ActionName(shortcut.action) != nil else {
            return .failure(Rejection(reason: .invalidAction(shortcut.action)))
        }
        if let entity = shortcut.entityIDs.first(where: { !EntityID.isValid($0) }) {
            return .failure(Rejection(reason: .invalidEntity(entity)))
        }
        return .success(combo)
    }
}
