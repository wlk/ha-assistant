import Testing

@testable import HAAssistantCore

@Suite("Shortcut validation")
struct ShortcutValidatorTests {
    private let good = Shortcut(name: "Good", keys: "ctrl+l", action: "light.toggle", entityIDs: ["light.a"])

    private func problem(_ shortcut: Shortcut) -> ShortcutProblem? {
        ShortcutValidator.validate([shortcut]).problems[0]
    }

    @Test("accepts a complete shortcut")
    func acceptsComplete() {
        #expect(problem(good) == nil)
        #expect(problem(good.setting(\.entityIDs, to: ["all"])) == nil)
        #expect(problem(good.setting(\.entityIDs, to: [])) == nil)
    }

    @Test("names what is missing or wrong")
    func findsProblems() {
        #expect(problem(good.setting(\.keys, to: "")) == .missingKeys)
        #expect(problem(good.setting(\.keys, to: "ctrl+nope")) == .invalidKeys(.unknownKey("nope")))
        #expect(problem(good.setting(\.keys, to: "shift+l")) == .needsModifier)
        #expect(problem(good.setting(\.action, to: " ")) == .missingAction)
        #expect(problem(good.setting(\.action, to: "light")) == .invalidAction("light"))
        #expect(problem(good.setting(\.entityIDs, to: ["light.a", "desk lamp"])) == .invalidEntity("desk lamp"))
    }

    @Test("the first shortcut keeps contested keys, later ones are flagged")
    func findsDuplicates() {
        let second = good.setting(\.name, to: "Second").setting(\.keys, to: "control + L")
        let problems = ShortcutValidator.validate([good, second]).problems
        #expect(problems == [1: .duplicateKeys(usedBy: "Good")])
    }

    @Test("disabled shortcuts do not occupy their keys and are not in conflict")
    func disabledDoesNotConflict() {
        let disabled = good.setting(\.isEnabled, to: false)
        #expect(ShortcutValidator.validate([disabled, good]).problems.isEmpty)
        #expect(ShortcutValidator.validate([good, disabled]).problems.isEmpty)
    }

    @Test("an unusable shortcut does not occupy its keys")
    func brokenDoesNotConflict() {
        let broken = good.setting(\.action, to: "")
        #expect(ShortcutValidator.validate([broken, good]).problems == [0: .missingAction])
    }

    @Test("every problem has its own message")
    func messages() {
        let problems: [ShortcutProblem] = [
            .missingKeys, .invalidKeys(.missingKey), .needsModifier, .duplicateKeys(usedBy: "X"), .missingAction,
            .invalidAction("x"), .invalidEntity("x"), .usedBySystem, .registrationFailed,
        ]
        #expect(problems.allSatisfy { !$0.message.isEmpty })
        #expect(Set(problems.map(\.message)).count == problems.count)
        #expect(ShortcutProblem.duplicateKeys(usedBy: "X").message.contains("X"))
    }
}
