import Foundation
import TestSupport
import Testing

@testable import HAAssistantCore

@Suite("Home Assistant client")
struct HomeAssistantClientTests {
    private let server = ServerConfig(url: "http://ha.test:8123/lovelace", token: " secret\n", timeoutSeconds: 0.5)
    private let toggle = Shortcut(action: "light.toggle", entityIDs: ["light.desk"])

    private func client(_ transport: StubTransport) throws -> HomeAssistantClient {
        try HomeAssistantClient(server: server, transport: transport)
    }

    /// Runs an action that has to fail. It may have run all the same, so it must not be sent again.
    private func expectFailure(
        _ expected: HomeAssistantError, _ transport: StubTransport, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let client = try client(transport)
        await #expect(throws: expected, sourceLocation: sourceLocation) { try await client.call(ServiceCall(toggle)) }
        #expect(transport.requests.count == 1, sourceLocation: sourceLocation)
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
        #expect(request.timeoutInterval == 0.5)
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == #"{"entity_id":"light.desk"}"#)
    }

    @Test("sends an empty object when there is no data")
    func sendsEmptyBody() async throws {
        let transport = StubTransport()
        try await client(transport).call(ServiceCall(Shortcut(action: "script.night")))
        #expect(transport.requests.first?.httpBody == Data("{}".utf8))
    }

    @Test("accepts any success status, not only 200", arguments: [201, 299])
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
        try await expectFailure(expected, StubTransport(status: status, body: body))
    }

    @Test("reports a redirect with its destination instead of following it", arguments: [301, 302, 303, 307, 308])
    func reportsRedirect(status: Int) async throws {
        let transport = StubTransport(status: status, headers: ["Location": "https://ha.test/"])
        try await expectFailure(.redirected(to: "https://ha.test/"), transport)
    }

    @Test(
        "explains connection problems",
        arguments: [
            (URLError.Code.cannotFindHost, HomeAssistantError.hostNotFound), (.dnsLookupFailed, .hostNotFound),
            (.cannotConnectToHost, .cannotConnect),
            (.notConnectedToInternet, .offline),
            (.serverCertificateUntrusted, .untrustedCertificate),
            (.serverCertificateHasUnknownRoot, .untrustedCertificate),
            (.serverCertificateHasBadDate, .untrustedCertificate),
            (.serverCertificateNotYetValid, .untrustedCertificate),
            (.secureConnectionFailed, .secureConnectionFailed),
        ])
    func mapsURLErrors(code: URLError.Code, expected: HomeAssistantError) async throws {
        try await expectFailure(expected, StubTransport(failure: code))
    }

    @Test(
        "an action without an answer may have run, so it is not sent again. Requests that only read tell the cause",
        arguments: [(URLError.Code.timedOut, HomeAssistantError.timedOut), (.networkConnectionLost, .connectionLost)])
    func noAnswer(code: URLError.Code, whenReading: HomeAssistantError) async throws {
        let transport = StubTransport(failure: code)
        try await expectFailure(.noAnswer, transport)
        await #expect(throws: whenReading) { try await client(transport).instance() }
    }

    @Test("a proxy that gave up waiting does not know how the action ended", arguments: [504, 524])
    func proxyTimeout(status: Int) async throws {
        let transport = StubTransport(status: status)
        try await expectFailure(.noAnswer, transport)
        await #expect(throws: HomeAssistantError.timedOut) { try await client(transport).instance() }
    }

    @Test("does not take a foreign answer for success", arguments: ["<html></html>", "", "{}"])
    func foreignAnswer(body: String) async throws {
        let transport = StubTransport(body: body)
        try await expectFailure(.invalidResponse, transport)
        await #expect(throws: HomeAssistantError.invalidResponse) { try await client(transport).instance() }
    }

    @Test("survives an answer that is nested absurdly deep")
    func deepAnswer() async throws {
        func answer(depth: Int) -> StubTransport {
            StubTransport(body: String(repeating: "[", count: depth) + String(repeating: "]", count: depth))
        }
        // Turning this into a `JSONValue` would use up the stack.
        try await client(answer(depth: 400)).call(ServiceCall(toggle))
        // Foundation itself refuses more than 512 levels.
        try await expectFailure(.invalidResponse, answer(depth: 100_000))
    }

    @Test("shortens endless messages from the server")
    func longMessage() async throws {
        let long = String(repeating: "x", count: 5000)
        let expected = String(repeating: "x", count: 300) + "…"
        try await expectFailure(.rejected(expected), StubTransport(status: 400, body: #"{"message":"\#(long)"}"#))
        try await expectFailure(.redirected(to: expected), StubTransport(status: 302, headers: ["Location": long]))
        let exact = String(repeating: "x", count: 300)
        try await expectFailure(.rejected(exact), StubTransport(status: 400, body: #"{"message":"\#(exact)"}"#))
    }

    @Test("refuses to start without a token, but not with the preset address, which many people keep")
    func needsToken() throws {
        #expect(throws: HomeAssistantError.notConfigured) {
            try HomeAssistantClient(server: server.setting(\.token, to: " \n"), transport: StubTransport())
        }
        _ = try HomeAssistantClient(server: ServerConfig(token: "secret"), transport: StubTransport())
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
        func proxies(for url: String) throws -> [AnyHashable: Any]? {
            let request = URLRequest(url: try #require(URL(string: url)))
            return URLSessionTransport.configuration(for: request).connectionProxyDictionary
        }
        #expect(try proxies(for: "http://127.0.0.1:5050/api/")?.isEmpty == true)
        #expect(try proxies(for: "http://ha.invalid/api/") == nil)
    }

    @Test("the timeout limits the whole exchange, not only the pauses in it")
    func limitsWholeExchange() throws {
        let request = URLRequest(url: try #require(URL(string: "http://ha.invalid/api/")), timeoutInterval: 7)
        #expect(URLSessionTransport.configuration(for: request).timeoutIntervalForResource == 7)
    }

    @Test("falls back to a sane timeout", arguments: [0, -1, .nan, .infinity, 9999])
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

        let empty = try await client(StubTransport(body: "[]")).catalog()
        #expect(empty.actions.isEmpty)
        #expect(empty.entities.isEmpty)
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

    @Test("every error has a message of its own, and only addresses are left out where others may read along")
    func errorsAreReadable() {
        let errors: [HomeAssistantError] = [
            .notConfigured, .invalidAddress("x"), .invalidAction("x"), .unauthorized, .forbidden, .notFound,
            .rejected(nil), .rejected("why"), .actionFailed(nil), .actionFailed("why"), .unexpectedStatus(502),
            .redirected(to: "x"), .invalidResponse, .entityNotFound("x"), .entityUnavailable("x"), .noAnswer, .timedOut,
            .connectionLost, .hostNotFound, .cannotConnect, .offline, .untrustedCertificate, .secureConnectionFailed,
            .blockedInDevelopment("x"), .other("x"),
        ]
        let messages = errors.map { $0.errorDescription ?? "" }
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(Set(messages).count == messages.count)
        for error in [HomeAssistantError.rejected("Bulb broken"), .actionFailed("Bulb broken")] {
            #expect(error.localizedDescription.contains("Bulb broken"))
        }
        #expect(HomeAssistantError.noAnswer.localizedDescription.contains("may have run"))
        let shortened = errors.filter { $0.discreetDescription != $0.localizedDescription }
        #expect(shortened == [.invalidAddress("x"), .redirected(to: "x")])
    }
}
