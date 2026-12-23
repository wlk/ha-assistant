import Testing

@testable import HAAssistantCore

@Suite("Service calls")
struct ServiceCallTests {
    @Test("splits the action and merges the target into the body")
    func buildsBody() throws {
        let call = try ServiceCall(
            Shortcut(action: "light.turn_on", entityIDs: ["light.desk"], data: ["brightness_pct": .integer(60)]))
        #expect(call.domain == "light")
        #expect(call.service == "turn_on")
        #expect(call.body == ["entity_id": .string("light.desk"), "brightness_pct": .integer(60)])
    }

    @Test("sends several entities as a list")
    func severalEntities() throws {
        let call = try ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.a", "light.b"]))
        #expect(call.body == ["entity_id": .array([.string("light.a"), .string("light.b")])])
    }

    @Test("needs no target")
    func noTarget() throws {
        #expect(try ServiceCall(Shortcut(action: "script.good_night")).body.isEmpty)
    }

    @Test("the entity field wins over one inside the data, which counts on its own")
    func entityPrecedence() throws {
        let data: [String: JSONValue] = ["entity_id": .string("light.from_data")]
        let both = try ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.field"], data: data))
        #expect(both.body["entity_id"] == .string("light.field"))
        let dataOnly = try ServiceCall(Shortcut(action: "light.toggle", data: data))
        #expect(dataOnly.body["entity_id"] == .string("light.from_data"))
    }

    @Test("knows the entities it names, however they were written")
    func namedEntities() throws {
        func names(_ value: JSONValue) throws -> [String] {
            try ServiceCall(Shortcut(action: "light.toggle", data: ["entity_id": value])).namedEntityIDs
        }
        #expect(try names(.string("light.a, Light.B")) == ["light.a", "light.b"])
        #expect(try names(.array([.string("light.a"), .integer(1), .string("light.b")])) == ["light.a", "light.b"])
        #expect(try names(.string("all")).isEmpty)
        #expect(try names(.null).isEmpty)
    }

    @Test("tolerates surrounding spaces and capitals")
    func normalizesAction() throws {
        let call = try ServiceCall(Shortcut(action: " Light.Toggle "))
        #expect(call.domain == "light")
        #expect(call.service == "toggle")
    }

    @Test(
        "rejects action names that could change the request path",
        arguments: [
            "", "light", "light.", ".toggle", "light.toggle.now", "light/toggle", "../config.x", "light.tog gle",
            "light.toggle?x", "łight.toggle",
        ])
    func rejectsBadActions(action: String) {
        #expect(throws: HomeAssistantError.invalidAction(action)) { try ServiceCall(Shortcut(action: action)) }
    }
}
