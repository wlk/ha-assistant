import Foundation
import TestSupport
import Testing

@testable import HAAssistantUI

/// Claims real names with macOS, but within one process. The smoke test does it with real copies of the app.
@MainActor
@Suite("Single instance")
struct SingleInstanceTests {
    private let name = "ha-assistant-tests.\(UUID().uuidString)"

    @Test("a second copy gives way, and the first one hears about it")
    func secondGivesWay() async throws {
        var opened = 0
        let first = try #require(SingleInstance(name: name) { opened += 1 })
        #expect(SingleInstance(name: name) {} == nil)
        #expect(await eventually { opened == 1 })
        #expect(SingleInstance(name: name) {} == nil)
        #expect(await eventually { opened == 2 })
        withExtendedLifetime(first) {}
    }

    @Test("a copy that has just quit is no reason to give way")
    func ownerIsGone() throws {
        var first = SingleInstance(name: name) {}
        #expect(first != nil)
        let owner = try #require(CFMessagePortCreateRemote(nil, name as CFString))
        #expect(SingleInstance.wake(owner))
        first = nil
        #expect(!SingleInstance.wake(owner))
        #expect(SingleInstance(name: name) {} != nil)
    }

    @Test("other apps are not in the way")
    func otherNames() throws {
        let first = try #require(SingleInstance(name: name) {})
        #expect(SingleInstance(name: "\(name).debug") {} != nil)
        withExtendedLifetime(first) {}
    }
}
