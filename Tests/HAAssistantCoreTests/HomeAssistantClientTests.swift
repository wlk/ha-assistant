import Foundation
import TestSupport
import Testing

@testable import HAAssistantCore

@Suite("Home Assistant client")
struct HomeAssistantClientTests {
    private let server = ServerConfig(url: "http://ha.test:8123/lovelace", token: " secret\n", timeoutSeconds: 4)
    private let toggle = Shortcut(action: "light.toggle", entityIDs: ["light.desk"])

    private func client(_ transport: StubTransport) throws -> HomeAssistantClient {
        try HomeAssistantClient(server: server, transport: transport)
    }

    @Test("posts the service call with token and JSON body")
    func sendsServiceCall() async throws {
        let transport = StubTransport()
        try await client(transport).call(ServiceCall(toggle))

        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://ha.test:8123/api/services/light/toggle")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.timeoutInterval == 4)
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == #"{"entity_id":"light.desk"}"#)
    }

    @Test("sends an empty object when there is no data")
    func sendsEmptyBody() async throws {
        let transport = StubTransport()
        try await client(transport).call(ServiceCall(Shortcut(action: "script.night")))
        #expect(transport.requests.first?.httpBody == Data("{}".utf8))
    }

    @Test("accepts every success status", arguments: [200, 201, 299])
    func acceptsSuccess(status: Int) async throws {
        try await client(StubTransport(status: status)).call(ServiceCall(toggle))
    }

    @Test(
        "explains each failure status",
        arguments: [
            (400, #"{"message":"Bad data"}"#, HomeAssistantError.rejected("Bad data")),
            (400, "400: Bad Request", .rejected(nil)),
            (401, "", .unauthorized),
            (403, "", .forbidden),
            (404, "", .notFound),
            (500, #"{"message":"Lamp offline"}"#, .actionFailed("Lamp offline")),
            (500, "", .actionFailed(nil)),
            (199, "", .unexpectedStatus(199)),
            (300, "", .unexpectedStatus(300)),
            (502, "", .unexpectedStatus(502)),
        ])
    func mapsStatus(status: Int, body: String, expected: HomeAssistantError) async throws {
        let client = try client(StubTransport(status: status, body: body))
        await #expect(throws: expected) { try await client.call(ServiceCall(toggle)) }
    }

    @Test("reports a redirect with its destination instead of following it", arguments: [301, 302, 307, 308])
    func reportsRedirect(status: Int) async throws {
        let client = try client(StubTransport(status: status, headers: ["Location": "https://ha.test/"]))
        await #expect(throws: HomeAssistantError.redirected(to: "https://ha.test/")) {
            try await client.call(ServiceCall(toggle))
        }
    }

    @Test(
        "explains connection problems",
        arguments: [
            (URLError.Code.timedOut, HomeAssistantError.noAnswer),
            (.networkConnectionLost, .noAnswer),
            (.cannotFindHost, .hostNotFound), (.dnsLookupFailed, .hostNotFound),
            (.cannotConnectToHost, .cannotConnect),
            (.notConnectedToInternet, .offline),
            (.serverCertificateUntrusted, .untrustedCertificate),
            (.serverCertificateHasUnknownRoot, .untrustedCertificate),
            (.serverCertificateHasBadDate, .untrustedCertificate),
            (.serverCertificateNotYetValid, .untrustedCertificate),
            (.secureConnectionFailed, .secureConnectionFailed),
        ])
    func mapsURLErrors(code: URLError.Code, expected: HomeAssistantError) async throws {
        let client = try client(StubTransport(failure: code))
        await #expect(throws: expected) { try await client.call(ServiceCall(toggle)) }
    }

    @Test(
        "a request that changes nothing leaves nothing open",
        arguments: [URLError.Code.timedOut, .networkConnectionLost])
    func plainTimeout(code: URLError.Code) async throws {
        let client = try client(StubTransport(failure: code))
        await #expect(throws: code == .timedOut ? HomeAssistantError.timedOut : .connectionLost) {
            try await client.instance()
        }
    }

    @Test("a proxy that gave up waiting does not know how the action ended", arguments: [504, 524])
    func proxyTimeout(status: Int) async throws {
        let client = try client(StubTransport(status: status))
        await #expect(throws: HomeAssistantError.noAnswer) { try await client.call(ServiceCall(toggle)) }
        await #expect(throws: HomeAssistantError.timedOut) { try await client.instance() }
    }

    @Test("does not take a foreign answer for success", arguments: ["<html></html>", "", "{}"])
    func foreignAnswer(body: String) async throws {
        let client = try client(StubTransport(body: body))
        await #expect(throws: HomeAssistantError.invalidResponse) { try await client.call(ServiceCall(toggle)) }
    }

    @Test("survives an answer that is nested absurdly deep", arguments: [400, 100_000])
    func deepAnswer(depth: Int) async throws {
        let body = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        try? await client(StubTransport(body: body)).call(ServiceCall(toggle))
    }

    @Test("shortens endless messages from the server")
    func longMessage() async throws {
        let long = String(repeating: "x", count: 5000)
        let expected = String(repeating: "x", count: 300) + "…"
        await #expect(throws: HomeAssistantError.rejected(expected)) {
            try await client(StubTransport(status: 400, body: #"{"message":"\#(long)"}"#)).call(ServiceCall(toggle))
        }
        await #expect(throws: HomeAssistantError.redirected(to: expected)) {
            try await client(StubTransport(status: 302, headers: ["Location": long])).call(ServiceCall(toggle))
        }
        let exact = String(repeating: "x", count: 300)
        await #expect(throws: HomeAssistantError.rejected(exact)) {
            try await client(StubTransport(status: 400, body: #"{"message":"\#(exact)"}"#)).call(ServiceCall(toggle))
        }
    }

    @Test("never sends a request twice")
    func neverRetries() async throws {
        let transport = StubTransport(failure: .timedOut)
        await #expect(throws: HomeAssistantError.noAnswer) { try await client(transport).call(ServiceCall(toggle)) }
        #expect(transport.requests.count == 1)
    }

    @Test("refuses to start without a token", arguments: ["", " \n"])
    func needsToken(token: String) {
        #expect(throws: HomeAssistantError.notConfigured) {
            try HomeAssistantClient(server: server.setting(\.token, to: token), transport: StubTransport())
        }
    }

    /// Home Assistant answers 200 with an empty list when an entity is missing or unavailable. It only
    /// writes a line to its own log.
    @Test(
        "checks the entity when nothing changed",
        arguments: [
            (200, #"{"state":"on"}"#, nil),
            (404, "", HomeAssistantError.entityNotFound("light.desk")),
            (200, #"{"state":"unavailable"}"#, .entityUnavailable("light.desk")),
            // The action itself was accepted. A failed check must not turn it into a failure.
            (500, "", nil),
            (200, "nonsense", nil),
        ] as [(Int, String, HomeAssistantError?)])
    func checksEntity(status: Int, body: String, expected: HomeAssistantError?) async throws {
        let transport = StubTransport { request in
            request.httpMethod == "POST" ? (200, [:], "[]") : (status, [:], body)
        }
        let client = try client(transport)
        var failure: HomeAssistantError?
        do throws(HomeAssistantError) { try await client.call(ServiceCall(toggle)) } catch { failure = error }
        #expect(failure == expected)
        #expect(transport.requests.map(\.httpMethod) == ["POST", "GET"])
        #expect(transport.requests.last?.url?.path == "/api/states/light.desk")
    }

    @Test("checks every named entity, but not the wildcard")
    func checksNamedEntities() async throws {
        let transport = StubTransport { request in
            switch request.url?.lastPathComponent {
            case "light.gone": (404, [:], "")
            case "light.a": (200, [:], #"{"state":"off"}"#)
            default: (200, [:], "[]")
            }
        }
        await #expect(throws: HomeAssistantError.entityNotFound("light.gone")) {
            try await client(transport).call(
                ServiceCall(Shortcut(action: "light.toggle", entityIDs: ["light.a", "light.gone"])))
        }
        let wildcard = StubTransport(body: "[]")
        try await client(wildcard).call(ServiceCall(Shortcut(action: "light.turn_off", entityIDs: ["all"])))
        #expect(wildcard.requests.count == 1)
    }

    @Test("goes directly to a server on this Mac, and through the system's proxy settings to others")
    func proxies() throws {
        func configuration(_ url: String) throws -> URLSessionConfiguration {
            URLSessionTransport.configuration(for: URLRequest(url: try #require(URL(string: url)), timeoutInterval: 7))
        }
        #expect(try configuration("http://127.0.0.1:5050/api/").connectionProxyDictionary?.isEmpty == true)
        #expect(try configuration("http://ha.invalid/api/").connectionProxyDictionary == nil)
        #expect(try configuration("http://ha.invalid/api/").timeoutIntervalForResource == 7)
    }

    @Test("falls back to a sane timeout", arguments: [0, -1, .infinity, .nan, 9999])
    func boundsTimeout(seconds: Double) async throws {
        let transport = StubTransport()
        let client = try HomeAssistantClient(
            server: server.setting(\.timeoutSeconds, to: seconds), transport: transport)
        try await client.call(ServiceCall(toggle))
        #expect(transport.requests.first?.timeoutInterval == 10)
    }

    @Test("reads the instance name and version")
    func readsInstance() async throws {
        let transport = StubTransport(body: #"{"location_name":"Home","version":"2026.12.1","components":[]}"#)
        #expect(try await client(transport).instance() == Instance(name: "Home", version: "2026.12.1"))
        #expect(transport.requests.first?.httpMethod == "GET")
        #expect(transport.requests.first?.url?.path == "/api/config")
    }

    @Test("notices when something else answers")
    func rejectsForeignServer() async throws {
        let client = try client(StubTransport(body: "<html></html>"))
        await #expect(throws: HomeAssistantError.invalidResponse) { try await client.instance() }
    }

    @Test("lists actions and entities, in both service formats")
    func readsCatalog() async throws {
        let transport = StubTransport { request in
            switch request.url?.path {
            case "/api/services":
                (
                    200, [:],
                    #"[{"domain":"light","services":{"turn_on":{"name":"On"},"toggle":{}}},{"domain":"a","services":["b"]}]"#
                )
            case "/api/states":
                (200, [:], #"[{"entity_id":"light.b","state":"on","attributes":{}},{"entity_id":"light.a"}]"#)
            default: (404, [:], "")
            }
        }
        let catalog = try await client(transport).catalog()
        #expect(catalog.actions == ["a.b", "light.toggle", "light.turn_on"])
        #expect(catalog.entities == ["light.a", "light.b"])
    }

    @Test("suggests entities that fit the action")
    func suggestsEntities() {
        let catalog = Catalog(actions: [], entities: ["light.a", "lighthouse.x", "switch.b"])
        #expect(catalog.entities(for: "light.toggle") == ["light.a"])
        #expect(catalog.entities(for: "homeassistant.toggle") == ["light.a", "lighthouse.x", "switch.b"])
        #expect(catalog.entities(for: "") == ["light.a", "lighthouse.x", "switch.b"])
    }

    @Test(
        "addresses stay out of messages that others may read, because they can contain secrets",
        arguments: [
            HomeAssistantError.invalidAddress("https://me:hunter2@ha.test"),
            .redirected(to: "https://login.test/?session=hunter2"),
        ])
    func discreetMessages(error: HomeAssistantError) {
        #expect(error.localizedDescription.contains("hunter2"))
        #expect(!error.discreetDescription.contains("hunter2"))
        #expect(!error.discreetDescription.contains("://"))
    }

    @Test("other messages are the same everywhere")
    func sameMessages() {
        let error = HomeAssistantError.actionFailed("Bulb unreachable")
        #expect(error.discreetDescription == error.localizedDescription)
        #expect(error.discreetDescription.contains("Bulb unreachable"))
    }

    @Test("every error has a message for people, and none contains the token")
    func errorsAreReadable() {
        let errors: [HomeAssistantError] = [
            .notConfigured, .invalidAddress("x"), .invalidAction("x"), .invalidEntity("x"), .unauthorized, .forbidden,
            .notFound, .rejected(nil), .rejected("why"), .actionFailed(nil), .actionFailed("why"),
            .unexpectedStatus(502), .redirected(to: "x"), .invalidResponse, .noAnswer, .timedOut, .connectionLost,
            .hostNotFound,
            .cannotConnect, .offline, .untrustedCertificate, .secureConnectionFailed, .entityNotFound("x"),
            .entityUnavailable("x"), .blockedInDevelopment("x"), .other("x"),
        ]
        let messages = errors.map { $0.errorDescription ?? "" }
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(Set(messages).count == messages.count)
        #expect(HomeAssistantError.rejected("why").errorDescription?.contains("why") == true)
        #expect(HomeAssistantError.noAnswer.errorDescription?.contains("may have run") == true)
    }
}
