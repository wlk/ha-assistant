import Foundation
import TestSupport
import Testing

@testable import HAAssistantUI

/// Claims real names with macOS, but within one process. The smoke test does it with real copies of the app.
@MainActor
@Suite("Single instance")
struct SingleInstanceTests {
    private final class Counter {
        var value = 0
    }

    private let name = "ha-assistant-tests.\(UUID().uuidString)"

    @Test("a second copy gives way, and the first one hears about it")
    func secondGivesWay() async throws {
        let opened = Counter()
        let first = try #require(SingleInstance(name: name) { opened.value += 1 })
        #expect(SingleInstance(name: name) {} == nil)
        #expect(await eventually { opened.value == 1 })
        #expect(SingleInstance(name: name) {} == nil)
        #expect(await eventually { opened.value == 2 })
        withExtendedLifetime(first) {}
    }

    @Test("the name is free again once the first copy is gone")
    func freesName() throws {
        var first = SingleInstance(name: name) {}
        #expect(first != nil)
        first = nil
        #expect(SingleInstance(name: name) {} != nil)
    }

    @Test("a copy that has just quit is no reason to give way")
    func ownerIsGone() throws {
        var first = SingleInstance(name: name) {}
        #expect(first != nil)
        let owner = try #require(CFMessagePortCreateRemote(nil, name as CFString))
        #expect(SingleInstance.wake(owner))
        first = nil
        #expect(!SingleInstance.wake(owner))
    }

    @Test("other apps are not in the way")
    func otherNames() throws {
        let first = try #require(SingleInstance(name: name) {})
        #expect(SingleInstance(name: "\(name).debug") {} != nil)
        withExtendedLifetime(first) {}
    }
}
