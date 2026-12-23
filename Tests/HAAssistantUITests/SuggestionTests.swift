import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: suggestions")
struct SuggestionLoadingTests {
    @Test("loads names from the server")
    func loads() async throws {
        let transport = StubTransport { request in
            request.url?.path == "/api/services"
                ? (200, [:], #"[{"domain":"light","services":{"toggle":{}}}]"#)
                : (200, [:], #"[{"entity_id":"light.desk"}]"#)
        }
        let pane = ShortcutsPane(model: try ModelFixture(.sample, transport: transport).model)
        pane.loadViewIfNeeded()
        pane.viewWillAppear()
        #expect(await eventually { pane.editor.actionField.numberOfItems == 1 })
        #expect(pane.editor.suggestionNote.isHidden)
    }

    @Test("says why there are none")
    func explainsAbsence() async throws {
        let offline = ShortcutsPane(
            model: try ModelFixture(.sample, transport: StubTransport(failure: .cannotFindHost)).model)
        offline.loadViewIfNeeded()
        offline.viewWillAppear()
        #expect(await eventually { offline.editor.suggestionNote.stringValue.hasPrefix("No suggestions.") })

        let fixture = try ModelFixture()
        let unconfigured = ShortcutsPane(model: fixture.model)
        unconfigured.loadViewIfNeeded()
        unconfigured.viewWillAppear()
        #expect(unconfigured.editor.suggestionNote.stringValue.hasPrefix("Connect to Home Assistant"))
        #expect(fixture.transport.requests.isEmpty)

        try fixture.model.update { $0.setting(\.server.token, to: "secret") }
        unconfigured.viewWillAppear()
        #expect(await eventually { unconfigured.editor.suggestionNote.stringValue.hasPrefix("No suggestions.") })
    }

    @Test("the explanation goes away once there are some")
    func clearsExplanation() async throws {
        let fixture = try ModelFixture(transport: StubTransport(body: "[]"))
        let pane = ShortcutsPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.viewWillAppear()
        #expect(!pane.editor.suggestionNote.isHidden)
        try fixture.model.update { $0.setting(\.server.token, to: "secret") }
        pane.viewWillAppear()
        #expect(await eventually { pane.editor.suggestionNote.isHidden })
    }
}
