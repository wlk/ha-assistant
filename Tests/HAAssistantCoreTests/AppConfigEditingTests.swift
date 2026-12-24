import HAAssistantCore
import Testing

@Suite("Editing the shortcut list")
struct AppConfigEditingTests {
    private let config = AppConfig(shortcuts: [Shortcut(name: "A"), Shortcut(name: "B"), Shortcut(name: "C")])
    private let changed = Shortcut(name: "X")

    private func names(_ config: AppConfig) -> [String] {
        config.shortcuts.map(\.name)
    }

    @Test("adds at the end")
    func adds() {
        #expect(names(config.addingShortcut(Shortcut(name: "D"))) == ["A", "B", "C", "D"])
        #expect(names(AppConfig().addingShortcut(Shortcut(name: "First"))) == ["First"])
    }

    @Test("finds the shortcut again after it moved")
    func followsMoves() throws {
        let second = try #require(config.reference(at: 1))
        let moved = AppConfig(shortcuts: [Shortcut(name: "New")] + config.shortcuts)
        #expect(moved.index(of: second) == 2)
        #expect(names(moved.removing(second)) == ["New", "A", "C"])
        #expect(names(moved.replacing(second, with: changed)) == ["New", "A", "X", "C"])
    }

    @Test("leaves everything alone if the shortcut is gone")
    func ignoresLostShortcuts() throws {
        let second = try #require(config.reference(at: 1))
        let others = AppConfig(shortcuts: [Shortcut(name: "A"), Shortcut(name: "Other"), Shortcut(name: "C")])
        #expect(others.index(of: second) == nil)
        #expect(others.removing(second) == others)
        #expect(others.replacing(second, with: changed) == others)
    }

    @Test("tells equal shortcuts apart by position")
    func equalShortcuts() throws {
        let twins = AppConfig(shortcuts: [Shortcut(), Shortcut(), Shortcut()])
        let last = try #require(twins.reference(at: 2))
        #expect(names(twins.replacing(last, with: changed)) == ["", "", "X"])
        #expect(twins.removing(last).shortcuts.count == 2)
    }

    @Test("there is nothing outside the list", arguments: [-1, 3])
    func outOfRange(index: Int) {
        #expect(config.reference(at: index) == nil)
    }
}
