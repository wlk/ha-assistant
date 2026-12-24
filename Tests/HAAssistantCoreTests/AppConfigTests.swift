import Foundation
import Testing

@testable import HAAssistantCore

@Suite("Configuration format")
struct AppConfigTests {
    private func decode(_ text: String) throws -> AppConfig {
        try AppConfig.decode(from: Data(text.utf8))
    }

    @Test("reads a complete file, and writes it back as readable JSON")
    func completeFile() throws {
        // The address keeps its slash, because it is saved the way it was written.
        let config = try decode(
            """
            {
              "version": 1,
              "server": {"url": "http://ha.test:8123/", "token": "secret", "timeout_seconds": 4},
              "launch_at_login": true,
              "shortcuts": [
                {"name": "Desk", "keys": "ctrl+opt+l", "action": "light.toggle", "entity_id": "light.desk"},
                {"name": "Evening", "keys": "f2", "action": "light.turn_on", "entity_id": ["light.a", "light.b"],
                 "data": {"brightness_pct": 60}, "enabled": false}
              ]
            }
            """)
        #expect(config.server == ServerConfig(url: "http://ha.test:8123/", token: "secret", timeoutSeconds: 4))
        #expect(config.launchAtLogin)
        #expect(
            config.shortcuts == [
                Shortcut(name: "Desk", keys: "ctrl+opt+l", action: "light.toggle", entityIDs: ["light.desk"]),
                Shortcut(
                    name: "Evening", keys: "f2", action: "light.turn_on", entityIDs: ["light.a", "light.b"],
                    data: ["brightness_pct": .integer(60)], isEnabled: false),
            ])

        let text = String(decoding: try config.encoded(), as: UTF8.self)
        #expect(try decode(text) == config)
        #expect(text.hasPrefix("{\n  \"launch_at_login\" : true,\n"))
        // Always in the same order, so that a change is easy to see in a diff.
        let settings = text.split(separator: "\n").filter { $0.hasPrefix("  \"") }
        #expect(settings == settings.sorted())
        #expect(text.contains(#""url" : "http://ha.test:8123/""#))
        #expect(text.contains(#""entity_id" : "light.desk""#))
        #expect(text.hasSuffix("  \"version\" : 1\n}\n"))
    }

    @Test("fills in defaults so a hand-written file can stay short")
    func decodesMinimalFile() throws {
        #expect(try decode("{}") == AppConfig())
        #expect(
            AppConfig().server == ServerConfig(url: "http://homeassistant.local:8123", token: "", timeoutSeconds: 10))
        #expect(try decode(#"{"shortcuts":[{},{"keys":"f5"}]}"#).shortcuts == [Shortcut(), Shortcut(keys: "f5")])
        #expect(Shortcut().isEnabled)
    }

    @Test(
        "splits comma-separated entities, in an array as well, and skips blanks",
        arguments: [
            (#"", light.a,light.b , ""#, ["light.a", "light.b"]),
            (#"["light.a, light.b", " "]"#, ["light.a", "light.b"]),
            (#"" ""#, []),
        ])
    func decodesEntityForms(json: String, entityIDs: [String]) throws {
        let config = try decode(#"{"shortcuts":[{"entity_id":\#(json)}]}"#)
        #expect(config.shortcuts.first?.entityIDs == entityIDs)
    }

    @Test("leaves out empty optional fields")
    func omitsEmptyFields() throws {
        let text = String(decoding: try AppConfig(shortcuts: [Shortcut(keys: "f1")]).encoded(), as: UTF8.self)
        #expect(!text.contains("entity_id"))
        #expect(!text.contains("data"))
        #expect(text.contains(#""enabled" : true"#))
    }

    @Test(
        "refuses a file written by a newer version",
        arguments: [#"{"version":2}"#, #"{"version":2,"theme":"dark"}"#])
    func rejectsNewerVersion(text: String) {
        #expect(throws: ConfigError.unsupportedVersion(2)) { try decode(text) }
    }

    @Test("says where a file is wrong")
    func reportsLocation() {
        #expect(throws: ConfigError.invalid("shortcuts[1].enabled has the wrong type")) {
            try decode(#"{"shortcuts":[{"keys":"f1"},{"enabled":"yes"}]}"#)
        }
        #expect(throws: ConfigError.invalid("server has the wrong type")) { try decode(#"{"server":[]}"#) }
        #expect(throws: ConfigError.invalid("the file has the wrong type")) { try decode("[]") }
    }

    @Test(
        "names misspelt settings instead of ignoring them",
        arguments: [
            (#"{"sever":{}}"#, "sever is not a known setting"),
            (#"{"server":{"uri":"http://ha.test"}}"#, "server.uri is not a known setting"),
            (#"{"shortcuts":[{},{"enable":false}]}"#, "shortcuts[1].enable is not a known setting"),
            (#"{"zone":1,"area":2}"#, "area is not a known setting"),
        ])
    func rejectsUnknownKeys(json: String, message: String) {
        #expect(throws: ConfigError.invalid(message)) { try decode(json) }
    }

    @Test("does not guess an address when a server is given without one")
    func missingAddress() throws {
        #expect(try decode(#"{"server":{"token":"secret"}}"#).server == ServerConfig(url: "", token: "secret"))
    }

    /// Foundation describes the first mistake without a period, and the second with one.
    @Test("rejects text that is not JSON, with a message that ends in one period", arguments: ["", "not json"])
    func rejectsBrokenJSON(text: String) {
        #expect {
            try decode(text)
        } throws: { error in
            error.localizedDescription.hasSuffix(".") && !error.localizedDescription.hasSuffix("..")
        }
    }

    @Test("a shortcut without a name is called after its action")
    func title() {
        #expect(Shortcut(name: "Desk", action: "light.toggle").title == "Desk")
        #expect(Shortcut(action: "light.toggle").title == "light.toggle")
        #expect(Shortcut().title == "Untitled shortcut")
    }
}
