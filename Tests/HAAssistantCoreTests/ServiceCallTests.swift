import Testing

@testable import HAAssistantCore

@Suite("Service calls")
struct ServiceCallTests {
    @Test(
        "adds the entities to the data. They win over an entity in there, which counts on its own",
        arguments: [
            (["light.a"], ["transition": .integer(2)], ["entity_id": .string("light.a"), "transition": .integer(2)]),
            (["light.a", "light.b"], [:], ["entity_id": .array([.string("light.a"), .string("light.b")])]),
            (["light.a"], ["entity_id": .string("light.data")], ["entity_id": .string("light.a")]),
            ([], ["entity_id": .string("light.data")], ["entity_id": .string("light.data")]),
        ] as [([String], [String: JSONValue], [String: JSONValue])])
    func buildsBody(entityIDs: [String], data: [String: JSONValue], body: [String: JSONValue]) throws {
        #expect(try ServiceCall(Shortcut(action: "light.turn_on", entityIDs: entityIDs, data: data)).body == body)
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
            "", "light", "light.", ".toggle", "light.toggle.now", "light/toggle", "light.toggle/x", "../config.x",
            "light.tog gle", "light.toggle?x", "łight.toggle",
        ])
    func rejectsBadActions(action: String) {
        #expect(throws: HomeAssistantError.invalidAction(action)) { try ServiceCall(Shortcut(action: action)) }
    }
}
