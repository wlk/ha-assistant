import Foundation
import Testing

@testable import HAAssistantCore

@Suite("Configuration format")
struct AppConfigTests {
    private func decode(_ text: String) throws -> AppConfig {
        try AppConfig.decode(from: Data(text.utf8))
    }

    @Test("reads a complete file")
    func decodesCompleteFile() throws {
        let config = try decode(
            """
            {
              "version": 1,
              "server": {"url": "http://ha.local:8123", "token": "secret", "timeout_seconds": 4},
              "launch_at_login": true,
              "shortcuts": [
                {"name": "Desk", "keys": "ctrl+opt+l", "action": "light.toggle",
                 "entity_id": "light.desk", "data": {"brightness_pct": 60}, "enabled": false}
              ]
            }
            """)
        #expect(config.server == ServerConfig(url: "http://ha.local:8123", token: "secret", timeoutSeconds: 4))
        #expect(config.launchAtLogin)
        #expect(
            config.shortcuts == [
                Shortcut(
                    name: "Desk", keys: "ctrl+opt+l", action: "light.toggle", entityIDs: ["light.desk"],
                    data: ["brightness_pct": .integer(60)], isEnabled: false)
            ])
    }

    @Test("fills in defaults so a hand-written file can stay short")
    func decodesMinimalFile() throws {
        #expect(try decode("{}") == AppConfig())
        let shortcut = try #require(try decode(#"{"shortcuts":[{"keys":"f5"}]}"#).shortcuts.first)
        #expect(shortcut == Shortcut(keys: "f5"))
        #expect(shortcut.isEnabled)
    }

    @Test("defaults point at the usual local address and hold no token")
    func defaults() {
        let config = AppConfig()
        #expect(config.version == 1)
        #expect(config.server.url == "http://homeassistant.local:8123")
        #expect(config.server.token.isEmpty)
        #expect(config.server.timeoutSeconds == 10)
        #expect(!config.launchAtLogin)
        #expect(config.shortcuts.isEmpty)
    }

    @Test(
        "accepts one entity, a comma-separated list or an array",
        arguments: [
            (#""light.a""#, ["light.a"]),
            (#""light.a, light.b""#, ["light.a", "light.b"]),
            (#"["light.a", "light.b"]"#, ["light.a", "light.b"]),
            (#""""#, []),
            (#"" , ""#, []),
        ])
    func decodesEntityForms(json: String, expected: [String]) throws {
        let config = try decode(#"{"shortcuts":[{"entity_id":\#(json)}]}"#)
        #expect(config.shortcuts.first?.entityIDs == expected)
    }

    @Test("writes readable JSON and reads back the same value")
    func roundTrip() throws {
        let config = AppConfig(
            server: ServerConfig(url: "https://ha.example/", token: "t", timeoutSeconds: 3),
            launchAtLogin: true,
            shortcuts: [
                Shortcut(name: "One", keys: "f1", action: "light.turn_on", entityIDs: ["light.a"]),
                Shortcut(
                    name: "Two", keys: "f2", action: "light.turn_on", entityIDs: ["light.a", "light.b"],
                    data: ["x": .bool(true)], isEnabled: false),
            ])
        let data = try config.encoded()
        #expect(try AppConfig.decode(from: data) == config)

        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""url" : "https://ha.example/""#))
        #expect(text.contains(#""timeout_seconds" : 3"#))
        #expect(text.contains(#""launch_at_login" : true"#))
        #expect(text.contains(#""entity_id" : "light.a""#))
        #expect(text.hasSuffix("}\n"))
    }

    @Test("leaves out empty optional fields")
    func omitsEmptyFields() throws {
        let text = String(decoding: try AppConfig(shortcuts: [Shortcut(keys: "f1")]).encoded(), as: UTF8.self)
        #expect(!text.contains("entity_id"))
        #expect(!text.contains("data"))
        #expect(text.contains(#""enabled" : true"#))
    }

    @Test("refuses a file written by a newer version")
    func rejectsNewerVersion() {
        #expect(throws: ConfigError.unsupportedVersion(2)) { try decode(#"{"version":2}"#) }
    }

    @Test("says where a file is wrong")
    func reportsLocation() {
        #expect(throws: ConfigError.invalid("shortcuts[1].enabled has the wrong type")) {
            try decode(#"{"shortcuts":[{"keys":"f1"},{"enabled":"yes"}]}"#)
        }
        #expect(throws: ConfigError.invalid("server has the wrong type")) { try decode(#"{"server":[]}"#) }
    }

    @Test(
        "names misspelt settings instead of ignoring them",
        arguments: [
            (#"{"sever":{}}"#, "sever is not a known setting"),
            (#"{"server":{"uri":"http://ha.local"}}"#, "server.uri is not a known setting"),
            (#"{"shortcuts":[{},{"enable":false}]}"#, "shortcuts[1].enable is not a known setting"),
            (#"{"zone":1,"area":2}"#, "area is not a known setting"),
        ])
    func rejectsUnknownKeys(json: String, message: String) {
        #expect(throws: ConfigError.invalid(message)) { try decode(json) }
    }

    @Test("does not guess an address when a server is given without one")
    func missingAddress() throws {
        #expect(try decode(#"{"server":{"token":"secret"}}"#).server.url.isEmpty)
    }

    @Test("rejects text that is not JSON", arguments: ["", "{", "not json"])
    func rejectsBrokenJSON(text: String) {
        #expect(throws: ConfigError.self) { try decode(text) }
    }

    @Test("a shortcut without a name is called after its action")
    func title() {
        #expect(Shortcut(name: "Desk", action: "light.toggle").title == "Desk")
        #expect(Shortcut(action: "light.toggle").title == "light.toggle")
        #expect(Shortcut().title == "Untitled shortcut")
    }

    @Test("messages about broken files end with one period")
    func punctuation() {
        for text in ["{", "not json", #"{"a": 1,}"#, #"{"server": []}"#, #"{"sever": 1}"#] {
            do {
                _ = try decode(text)
                Issue.record("\(text) was accepted")
            } catch {
                let message = error.localizedDescription
                #expect(message.hasSuffix(".") && !message.hasSuffix(".."), "\(message)")
            }
        }
    }

    @Test("changes are made on a copy")
    func settingReturnsCopy() {
        let original = Shortcut(name: "A")
        let changed = original.setting(\.name, to: "B")
        #expect(original.name == "A")
        #expect(changed.name == "B")
    }
}
