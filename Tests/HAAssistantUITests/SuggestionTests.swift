import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: suggestions")
struct SuggestionTests {
    @Test("loads names from the server")
    func loads() async throws {
        let transport = StubTransport { request in
            request.url?.path == "/api/services"
                ? (200, [:], #"[{"domain":"light","services":{"toggle":{}}}]"#)
                : (200, [:], #"[{"entity_id":"light.desk"}]"#)
        }
        // Many people keep the preset address and only add a token.
        let config = AppConfig.sample.setting(\.server, to: ServerConfig(token: "secret"))
        let fixture = try ModelFixture(config, transport: transport)
        let pane = ShortcutsPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.viewWillAppear()
        #expect(await eventually { pane.editor.actionField.numberOfItems == 1 })
        #expect(pane.editor.suggestionNote.isHidden)
    }

    @Test("asks for a token first. The hint goes away once names could be loaded")
    func needsToken() async throws {
        let fixture = try ModelFixture(transport: StubTransport(body: "[]"))
        let pane = ShortcutsPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.viewWillAppear()
        let note = pane.editor.suggestionNote
        #expect(note.stringValue.hasPrefix("Connect to Home Assistant"))
        #expect(!note.isHidden)

        try fixture.model.update { $0.setting(\.server.token, to: "secret") }
        pane.viewWillAppear()
        #expect(await eventually { note.isHidden })
    }

    @Test(
        "says why there are none, until the server answers",
        arguments: [("http://ha.invalid", HomeAssistantError.hostNotFound), ("http://wrong.test", .invalidResponse)])
    func explainsAbsence(address: String, reason: HomeAssistantError) async throws {
        let transport = StubTransport { request in
            switch request.url?.host() {
            case "ha.invalid": throw URLError(.cannotFindHost)
            // Not Home Assistant: the answer looks right for entities, but not for actions.
            case "wrong.test": (200, [:], StubTransport.changed)
            default: (200, [:], "[]")
            }
        }
        let failing = ServerConfig(url: address, token: "secret")
        let fixture = try ModelFixture(AppConfig(server: failing), transport: transport)
        let pane = ShortcutsPane(model: fixture.model)
        pane.loadViewIfNeeded()
        let note = pane.editor.suggestionNote
        pane.viewWillAppear()
        #expect(await eventually { note.stringValue == "No suggestions. \(reason.localizedDescription)" })

        try fixture.model.update { _ in AppConfig() }
        pane.viewWillAppear()
        #expect(note.stringValue.hasPrefix("Connect to Home Assistant"))

        try fixture.model.update { $0.setting(\.server, to: failing) }
        pane.viewWillAppear()
        #expect(await eventually { note.stringValue.hasPrefix("No suggestions.") })

        try fixture.model.update { $0.setting(\.server.url, to: "http://ha.test") }
        pane.viewWillAppear()
        #expect(await eventually { note.isHidden })
    }
}
