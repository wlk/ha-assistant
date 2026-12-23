import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Menu")
struct MenuContentTests {
    private func content(_ fixture: ModelFixture) -> MenuContent {
        MenuContent(model: fixture.model, openSettings: {})
    }

    private func titles(_ fixture: ModelFixture) -> [String] {
        content(fixture).items().map { $0.isSeparatorItem ? "-" : $0.title }
    }

    @Test("lists enabled shortcuts, then settings and quit")
    func listsShortcuts() throws {
        let hidden = Shortcut(name: "Hidden", keys: "ctrl+h", action: "light.toggle", isEnabled: false)
        let fixture = try ModelFixture(AppConfig.sample.addingShortcut(hidden))
        #expect(titles(fixture) == ["Desk", "Movie", "-", "Settings…", "Quit HA assistant"])
    }

    @Test("shows the keys next to the name")
    func showsKeys() throws {
        let item = try #require(content(ModelFixture(.sample)).items().first)
        #expect(item.keyEquivalentModifierMask == [.control, .option])
        #expect(item.keyEquivalent.count == 1)
        #expect(item.isEnabled)
    }

    @Test("choosing an item runs its action")
    func runsAction() async throws {
        let fixture = try ModelFixture(.sample)
        let item = try #require(content(fixture).items().first)
        #expect(NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item))
        #expect(await eventually { fixture.model.lastOutcome != nil })
        #expect(fixture.transport.requests.first?.url?.path == "/api/services/light/toggle")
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

    @Test("says so when there are no shortcuts")
    func emptyState() throws {
        let fixture = try ModelFixture(AppConfig.sample.setting(\.shortcuts, to: []))
        #expect(titles(fixture).first == "No shortcuts yet")
    }

    @Test("shows the most important message only")
    func messages() async throws {
        let unconfigured = try ModelFixture()
        #expect(content(unconfigured).message?.contains("token") == true)

        let fixture = try ModelFixture(.sample, transport: StubTransport(status: 401))
        #expect(content(fixture).message == nil)
        await fixture.model.run(AppConfig.sample.shortcuts[0]).value
        #expect(content(fixture).message?.hasPrefix("Desk: Home Assistant did not accept") == true)
        let note = try #require(content(fixture).items().first { $0.title.hasPrefix("Desk: ") })
        #expect((note.view?.frame.width ?? 0) > 200)
        #expect((note.view?.frame.height ?? 0) > 10)

        try Data("{".utf8).write(to: fixture.model.configFileURL)
        fixture.model.reload()
        #expect(content(fixture).message?.contains("config file is not valid") == true)
    }

    @Test("confirms success with the time")
    func successMessage() async throws {
        let fixture = try ModelFixture(.sample)
        await fixture.model.run(AppConfig.sample.shortcuts[0]).value
        #expect(content(fixture).message?.hasPrefix("Desk: done at ") == true)
    }
}

@Suite("Menu bar icon")
struct MenuBarIconTests {
    private func outcome(_ error: HomeAssistantError?) async throws -> AppModel.Outcome {
        let status = error == nil ? 200 : 401
        let fixture = try ModelFixture(.sample, transport: StubTransport(status: status))
        await fixture.model.run(AppConfig.sample.shortcuts[0]).value
        return try #require(fixture.model.lastOutcome)
    }

    @Test("reacts once to each result and calms down when seen")
    func indicator() async throws {
        let success = try await outcome(nil)
        let failure = try await outcome(.unauthorized)

        let start = OutcomeIndicator(lastSeen: nil)
        #expect(start.icon == .idle)
        #expect(start.updated(with: nil).icon == .idle)
        #expect(start.updated(with: success).icon == .done)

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
