import Foundation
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

    @Test("a wrong token runs nothing")
    func wrongToken() async throws {
        await #expect(throws: HomeAssistantError.unauthorized) {
            try await client(token: "wrong").call(ServiceCall(toggle))
        }
        #expect(server.calls.isEmpty)
    }

    @Test("gives up after the configured time and does not send again")
    func timesOut() async throws {
        server.respond(to: "/api/services/light/toggle", with: MockResponse(delay: .seconds(3)))
        let start = ContinuousClock.now
        await #expect(throws: HomeAssistantError.noAnswer) {
            try await client(timeout: 0.3).call(ServiceCall(toggle))
        }
        #expect(ContinuousClock.now - start < .seconds(2))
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
            try await client(port.origin, timeout: 0.5).call(ServiceCall(toggle))
        }
    }

    @Test("does not report success for an entity Home Assistant skipped")
    func skippedEntities() async throws {
        await #expect(throws: HomeAssistantError.entityNotFound("light.dsk")) {
            try await client().call(ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.dsk"])))
        }
        await #expect(throws: HomeAssistantError.entityUnavailable("light.garage")) {
            try await client().call(ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.garage"])))
        }
    }

    @Test("reports an unknown action")
    func unknownAction() async throws {
        await #expect(throws: HomeAssistantError.rejected(nil)) {
            try await client().call(ServiceCall(Shortcut(action: "light.togle")))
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

    @Test("reports a server that is not there")
    func reportsMissingServer() async throws {
        server.stop()
        try await Task.sleep(for: .milliseconds(50))
        await #expect(throws: HomeAssistantError.cannotConnect) { try await client().call(ServiceCall(toggle)) }
    }
}
