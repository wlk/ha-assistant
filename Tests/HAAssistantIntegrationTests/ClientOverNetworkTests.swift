import MockHomeAssistant
import Testing

@testable import HAAssistantCore

/// The real client over real HTTP, against a server that only exists on this Mac.
@Suite("Client over the network")
struct ClientOverNetworkTests {
    private let server: MockHomeAssistantServer
    private let origin: String

    init() async throws {
        server = try MockHomeAssistantServer()
        origin = try await server.start()
    }

    private func client(
        _ address: String? = nil, token: String = MockHomeAssistantServer.token, timeout: Double = 5
    ) throws -> HomeAssistantClient {
        let address = address ?? origin
        return try HomeAssistantClient(
            server: ServerConfig(url: address, token: token, timeoutSeconds: timeout),
            transport: DefaultTransport.make(environment: [DefaultTransport.mockServerVariable: address]))
    }

    private let toggle = Shortcut(action: "light.toggle", entityIDs: ["light.desk"], data: ["transition": .integer(2)])

    @Test("runs an action")
    func runsAction() async throws {
        try await client().call(ServiceCall(toggle))
        #expect(server.calls == [.init(action: "light.toggle", body: #"{"entity_id":"light.desk","transition":2}"#)])
    }

    @Test("reads instance and catalog")
    func readsMetadata() async throws {
        #expect(try await client().instance() == Instance(name: "Mock Home", version: "2026.12.0"))
        let catalog = try await client().catalog()
        #expect(catalog.actions.contains("light.toggle"))
        #expect(catalog.entities(for: "light.toggle") == ["light.desk", "light.garage", "light.kitchen"])
        #expect(server.calls.isEmpty)
    }

    @Test("gives up after the configured time and does not send again")
    func timesOut() async throws {
        // Sooner than the default timeout of 10 seconds. A client that ignored the configured one would succeed.
        server.respond(to: "/api/services/light/toggle", with: MockResponse(delay: .seconds(3)))
        await #expect(throws: HomeAssistantError.noAnswer) {
            try await client(timeout: 1).call(ServiceCall(toggle))
        }
        #expect(server.calls.count == 1)
    }

    @Test("does not follow a redirect, so the token stays with this server")
    func refusesRedirect() async throws {
        let other = try MockHomeAssistantServer()
        let otherOrigin = try await other.start()
        server.respond(
            to: "/api/services/light/toggle",
            with: MockResponse(status: 307, headers: ["Location": "\(otherOrigin)/api/services/light/toggle"]))
        await #expect(throws: HomeAssistantError.redirected(to: "\(otherOrigin)/api/services/light/toggle")) {
            try await client().call(ServiceCall(toggle))
        }
        #expect(other.requestCount == 0)
    }

    @Test("passes on Home Assistant's explanation of a failure")
    func passesOnFailure() async throws {
        server.respond(
            to: "/api/services/light/toggle", with: MockResponse(status: 500, body: #"{"message":"Bulb unreachable"}"#))
        await #expect(throws: HomeAssistantError.actionFailed("Bulb unreachable")) {
            try await client().call(ServiceCall(toggle))
        }
    }

    @Test("tells what is wrong with the token, the action or the entity, even if Home Assistant reports success")
    func refusals() async throws {
        await #expect(throws: HomeAssistantError.unauthorized) {
            try await client(token: "wrong").call(ServiceCall(toggle))
        }
        #expect(server.calls.isEmpty)
        await #expect(throws: HomeAssistantError.rejected(nil)) {
            try await client().call(ServiceCall(Shortcut(action: "light.togle")))
        }
        await #expect(throws: HomeAssistantError.entityNotFound("light.dsk")) {
            try await client().call(ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.dsk"])))
        }
        await #expect(throws: HomeAssistantError.entityUnavailable("light.garage")) {
            try await client().call(ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.garage"])))
        }
    }

    @Test("sends once even if the connection drops after the request was read")
    func droppedConnection() async throws {
        server.respond(to: "/api/services/light/toggle", with: .dropped)
        await #expect(throws: HomeAssistantError.noAnswer) { try await client().call(ServiceCall(toggle)) }
        #expect(server.calls.count == 1)
    }

    @Test("knows that nothing ran if the connection never opened")
    func neverConnected() async throws {
        let port = try DeafPort()
        await #expect(throws: HomeAssistantError.cannotConnect) {
            try await client(port.origin, timeout: 0.1).call(ServiceCall(toggle))
        }
        // Nothing listens on port 1, so macOS refuses the connection.
        await #expect(throws: HomeAssistantError.cannotConnect) {
            try await client("http://127.0.0.1:1").call(ServiceCall(toggle))
        }
    }

    @Test("explains https on a server that only speaks http")
    func httpsOnPlainServer() async throws {
        let secure = origin.replacing("http://", with: "https://")
        await #expect(throws: HomeAssistantError.secureConnectionFailed) {
            try await client(secure).call(ServiceCall(toggle))
        }
        #expect(server.calls.isEmpty)
    }
}
