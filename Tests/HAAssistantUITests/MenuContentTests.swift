import AppKit
import TestSupport
import Testing

@testable import HAAssistantCore
@testable import HAAssistantUI

@Suite("Menu")
struct MenuContentTests {
    private func content(_ fixture: ModelFixture) -> MenuContent {
        MenuContent(model: fixture.model, openSettings: {})
    }

    private func titles(_ fixture: ModelFixture) -> [String] {
        content(fixture).items().map { $0.isSeparatorItem ? "-" : $0.title }
    }

    @Test("lists enabled shortcuts, then settings and quit, and says so when there are none")
    func listsShortcuts() throws {
        let hidden = Shortcut(name: "Hidden", keys: "ctrl+h", action: "light.toggle", isEnabled: false)
        let fixture = try ModelFixture(AppConfig.sample.addingShortcut(hidden))
        #expect(titles(fixture) == ["Desk", "Movie", "-", "Settings…", "Quit HA assistant"])
        for none in [[], [hidden]] {
            try fixture.model.update { $0.setting(\.shortcuts, to: none) }
            #expect(titles(fixture).first == "No shortcuts yet")
        }
    }

    @Test("shows the keys next to the name")
    func showsKeys() throws {
        let item = try #require(content(ModelFixture(.sample)).items().first)
        #expect(item.keyEquivalentModifierMask == [.control, .option])
        #expect(item.keyEquivalent.count == 1)
        #expect(item.isEnabled)
    }

    @Test("choosing an item runs its action, and the menu confirms it with the time")
    func runsAction() async throws {
        let fixture = try ModelFixture(.sample)
        let item = try #require(content(fixture).items().first)
        #expect(NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item))
        #expect(await eventually { fixture.model.lastOutcome != nil })
        #expect(fixture.transport.requests.first?.url?.path == "/api/services/light/toggle")
        #expect(content(fixture).message?.hasPrefix("Desk: done at ") == true)
    }

    @Test("a shortcut with a problem is shown but cannot be chosen")
    func showsProblem() throws {
        let broken = AppConfig.sample.shortcuts[0].setting(\.action, to: "")
        let item = try #require(
            content(ModelFixture(AppConfig.sample.setting(\.shortcuts, to: [broken]))).items().first)
        #expect(!item.isEnabled)
        #expect(item.toolTip == ShortcutProblem.missingAction.message)
        #expect(item.image != nil)
    }

    @Test("shows the most important message only")
    func messages() async throws {
        let unconfigured = try ModelFixture()
        #expect(content(unconfigured).message?.contains("token") == true)

        let fixture = try ModelFixture(.sample, transport: StubTransport(status: 401))
        #expect(content(fixture).message == nil)
        await fixture.model.run(AppConfig.sample.shortcuts[0]).value
        #expect(content(fixture).message?.hasPrefix("Desk: Home Assistant did not accept") == true)
        // Titles of menu items do not wrap, so a view shows the text. Without a size it could not be seen.
        let note = try #require(content(fixture).items().first { $0.title.hasPrefix("Desk: ") })
        #expect((note.view?.frame.width ?? 0) > 200)
        #expect((note.view?.frame.height ?? 0) > 10)

        for broken in [unconfigured, fixture] {
            try broken.breakFile()
            broken.model.reload()
            #expect(content(broken).message?.contains("config file is not valid") == true)
        }
    }
}

@Suite("Menu bar icon")
struct MenuBarIconTests {
    @Test("reacts once to each result and calms down when seen")
    func indicator() {
        let success = outcome(nil)
        let failure = outcome(.unauthorized)

        let start = OutcomeIndicator(lastSeen: nil)
        #expect(start.icon == .idle)
        #expect(start.updated(with: nil).icon == .idle)
        #expect(start.updated(with: success).icon == .done)
        #expect(start.updated(with: outcome(.noAnswer)).icon == .unsure)

        let failed = start.updated(with: success).updated(with: failure)
        #expect(failed.icon == .attention)
        #expect(failed.updated(with: failure).icon == .attention)
        #expect(failed.acknowledged().icon == .idle)
        #expect(failed.acknowledged().updated(with: failure).icon == .idle)
    }

    @Test("each state is a different template image")
    func images() throws {
        let pictures = try MenuBarIcon.allCases.map { icon in
            #expect(icon.image.isTemplate)
            return try #require(icon.image.tiffRepresentation)
        }
        #expect(Set(pictures).count == MenuBarIcon.allCases.count)
        #expect(Set(MenuBarIcon.allCases.map(\.image.accessibilityDescription)).count == MenuBarIcon.allCases.count)
    }
}
