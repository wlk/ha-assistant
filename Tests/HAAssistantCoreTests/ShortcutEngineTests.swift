import TestSupport
import Testing

@testable import HAAssistantCore

@MainActor
@Suite("Shortcut engine")
struct ShortcutEngineTests {
    private final class Log {
        var names: [String] = []
    }

    private let hotKeys = FakeHotKeys()
    private let log = Log()
    private let engine: ShortcutEngine

    private let one = Shortcut(name: "One", keys: "ctrl+1", action: "light.toggle")
    private let two = Shortcut(name: "Two", keys: "ctrl+2", action: "light.toggle")

    init() {
        let log = log
        engine = ShortcutEngine(hotKeys: hotKeys) { log.names.append($0.name) }
    }

    @Test("each key press runs its own shortcut, once per press")
    func firesMatchingShortcut() throws {
        engine.apply([one, two])
        try hotKeys.press("ctrl+2")
        try hotKeys.press("ctrl+1")
        try hotKeys.press("ctrl+1")
        try hotKeys.press("ctrl+3")
        #expect(log.names == ["Two", "One", "One"])
    }

    @Test("one broken shortcut leaves the others working")
    func isolatesProblems() {
        engine.apply([one.setting(\.keys, to: "ctrl+nope"), two])
        #expect(hotKeys.registered == ["ctrl+2"])
        #expect(engine.problems == [0: .invalidKeys(.unknownKey("nope"))])
    }

    @Test("disabled shortcuts are not registered")
    func skipsDisabled() {
        engine.apply([one.setting(\.isEnabled, to: false), two])
        #expect(hotKeys.registered == ["ctrl+2"])
        #expect(engine.problems.isEmpty)
    }

    @Test("applying again replaces the previous set")
    func replacesPrevious() {
        engine.apply([one])
        engine.apply([two])
        #expect(hotKeys.registered == ["ctrl+2"])
    }

    @Test("reports a combination the system refuses and registers the rest")
    func reportsRefusal() throws {
        hotKeys.refused = [try KeyCombo(parsing: "ctrl+1"): .rejected(status: -9878)]
        engine.apply([one, two])
        #expect(engine.problems == [0: .registrationFailed])
        #expect(hotKeys.registered == ["ctrl+2"])
    }

    @Test("names keys that macOS uses itself")
    func reportsSystemUse() throws {
        hotKeys.refused = [try KeyCombo(parsing: "ctrl+1"): .usedBySystem]
        engine.apply([one])
        #expect(engine.problems == [0: .usedBySystem])
    }

    @Test("tries refused keys again, because their other user may be gone")
    func retriesRefused() throws {
        hotKeys.refused = [try KeyCombo(parsing: "ctrl+1"): .usedBySystem]
        engine.apply([one])
        hotKeys.refused = [:]
        engine.pause(for: .menu)
        #expect(engine.problems == [0: .usedBySystem])
        engine.resume(from: .menu)
        #expect(engine.problems.isEmpty)
        #expect(hotKeys.registered == ["ctrl+1"])
    }

    @Test("nothing fires while paused, and everything returns afterwards")
    func pauses() throws {
        engine.apply([one])
        engine.pause(for: .menu)
        #expect(hotKeys.registered.isEmpty)
        try hotKeys.press("ctrl+1")
        #expect(log.names.isEmpty)
        engine.resume(from: .menu)
        #expect(hotKeys.registered == ["ctrl+1"])
    }

    @Test("stays paused until every reason is gone")
    func nestedPauses() {
        engine.apply([one])
        engine.pause(for: .menu)
        engine.pause(for: .recording)
        engine.resume(from: .menu)
        #expect(hotKeys.registered.isEmpty)
        engine.resume(from: .recording)
        #expect(hotKeys.registered == ["ctrl+1"])
    }

    @Test("a change made while paused takes effect on resume")
    func appliesWhilePaused() {
        engine.apply([one])
        engine.pause(for: .recording)
        engine.apply([two])
        #expect(hotKeys.registered.isEmpty)
        engine.resume(from: .recording)
        #expect(hotKeys.registered == ["ctrl+2"])
    }

    @Test("resuming without a pause changes nothing")
    func unbalancedResume() {
        engine.apply([one])
        engine.resume(from: .menu)
        #expect(hotKeys.registered == ["ctrl+1"])
    }
}
