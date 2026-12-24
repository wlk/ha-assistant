import Carbon.HIToolbox
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// Real registrations with macOS. The combinations use all four modifiers and rare function keys, and
/// presses are simulated inside this process, so nothing is typed on the computer.
@Suite("Carbon hot keys", .serialized)
struct CarbonHotKeysTests {
    private final class Log {
        var presses: [String] = []
    }

    private let hotKeys = CarbonHotKeys()
    private let log = Log()

    private func register(_ key: String) throws {
        let log = log
        try hotKeys.register(KeyCombo(parsing: "ctrl+opt+shift+cmd+\(key)")) { log.presses.append(key) }
    }

    private func press(id: UInt32, signature: OSType = CarbonHotKeys.signature) -> OSStatus {
        pressHotKey(id: id, signature: signature)
    }

    @Test("runs the action that belongs to the pressed keys, and leaves the hot keys of other code alone")
    func runsMatchingAction() throws {
        try register("f18")
        try register("f19")
        #expect(press(id: 1, signature: 1) == OSStatus(eventNotHandledErr))
        // There are only two.
        #expect(press(id: 3) == OSStatus(eventNotHandledErr))
        #expect(press(id: 2) == noErr)
        #expect(press(id: 1) == noErr)
        #expect(log.presses == ["f19", "f18"])
    }

    @Test("reports keys that are already taken")
    func reportsTaken() throws {
        try register("f18")
        #expect(throws: HotKeyError.rejected(status: OSStatus(eventHotKeyExistsErr))) { try register("f18") }
    }

    @Test("refuses keys macOS uses itself, because their presses never arrive. It asks once for a set of hot keys")
    func refusesSystemShortcuts() throws {
        let combo = try KeyCombo(parsing: "ctrl+opt+shift+cmd+f17")
        var questions = 0
        var taken: Set = [combo]
        let hotKeys = CarbonHotKeys {
            questions += 1
            return taken
        }
        for _ in 1...2 { #expect(throws: HotKeyError.usedBySystem) { try hotKeys.register(combo) {} } }
        #expect(questions == 1)

        // Somebody frees the keys in System Settings. That counts for the next set.
        taken = []
        hotKeys.unregisterAll()
        try hotKeys.register(combo) {}
    }

    @Test("a late event for a removed hot key runs nothing, not even the action registered after it")
    func ignoresLateEvents() throws {
        try register("f18")
        hotKeys.unregisterAll()
        try register("f18")
        #expect(press(id: 1) == OSStatus(eventNotHandledErr))
        #expect(log.presses.isEmpty)
        #expect(press(id: 2) == noErr)
        #expect(log.presses == ["f18"])
    }
}
