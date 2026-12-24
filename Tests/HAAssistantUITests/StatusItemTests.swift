import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

extension StatusItemController {
    /// The icon that is really in the menu bar.
    fileprivate var shownIcon: MenuBarIcon? {
        MenuBarIcon.allCases.first {
            $0.image.accessibilityDescription == statusItem.button?.image?.accessibilityDescription
        }
    }
}

@Suite("Status item")
struct StatusItemTests {
    private let reported = Counter()
    private let menu = NSMenu()

    private func item(for fixture: ModelFixture) -> StatusItemController {
        let reported = reported
        return StatusItemController(model: fixture.model, openSettings: {}, onOutcome: { _ in reported.value += 1 })
    }

    private func run(on fixture: ModelFixture) async {
        await fixture.model.run(AppConfig.sample.shortcuts[0]).value
    }

    @Test("hot keys rest while the menu is open, because the menu reacts to the same keys")
    func pausesForMenu() throws {
        let fixture = try ModelFixture(.sample)
        let item = item(for: fixture)
        item.menuWillOpen(menu)
        #expect(fixture.hotKeys.registered.isEmpty)
        item.menuDidClose(menu)
        #expect(fixture.hotKeys.registered == ["ctrl+opt+l", "ctrl+opt+m"])
    }

    @Test("confirms success for a moment, and reports it once")
    func success() async throws {
        let fixture = try ModelFixture(.sample)
        let item = item(for: fixture)
        #expect(item.shownIcon == .idle)
        await run(on: fixture)
        #expect(item.shownIcon == .done)
        #expect(await eventually { item.shownIcon == .idle })
        #expect(reported.value == 1)
    }

    @Test(
        "a failure is reported once and stays until the menu has been opened. No answer looks different",
        arguments: [
            (StubTransport(status: 401), MenuBarIcon.attention), (StubTransport(failure: .timedOut), .unsure),
        ])
    func failure(transport: StubTransport, icon: MenuBarIcon) async throws {
        let fixture = try ModelFixture(.sample, transport: transport)
        let item = item(for: fixture)
        await run(on: fixture)
        #expect(item.shownIcon == icon)
        try fixture.model.update { $0.addingShortcut() }
        #expect(item.shownIcon == icon)
        #expect(reported.value == 1)
        item.menuWillOpen(menu)
        #expect(item.shownIcon == .idle)
    }

    /// An open menu does not show what happens now.
    @Test("a failure that arrives while the menu is open can still be seen afterwards")
    func failureWhileOpen() async throws {
        let fixture = try ModelFixture(.sample, transport: StubTransport(status: 401))
        let item = item(for: fixture)
        // Twice, because the same failure again is a new one.
        for count in 1...2 {
            item.menuWillOpen(menu)
            await run(on: fixture)
            item.menuDidClose(menu)
            #expect(item.shownIcon == .attention)
            #expect(reported.value == count)
        }
    }

    @Test("shows a broken config file until it is repaired")
    func brokenFile() throws {
        let fixture = try ModelFixture(.sample)
        try fixture.breakFile()
        fixture.model.reload()
        let item = item(for: fixture)
        #expect(item.shownIcon == .attention)
        item.menuWillOpen(menu)
        item.menuDidClose(menu)
        #expect(item.shownIcon == .attention)
        try fixture.editFile { $0 }
        fixture.model.reload()
        #expect(item.shownIcon == .idle)
    }
}
