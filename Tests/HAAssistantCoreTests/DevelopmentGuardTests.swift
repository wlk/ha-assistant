import Foundation
import TestSupport
import Testing

@testable import HAAssistantCore

/// Addresses in these tests cannot exist: `.invalid` never resolves (RFC 2606) and 192.0.2.0/24 is
/// reserved for examples (RFC 5737). Mutation testing breaks the guard on purpose, and even then no
/// request may reach a real server.
@Suite("Development guard")
struct DevelopmentGuardTests {
    private func send(to url: String, allowing origin: String?) async throws -> Int {
        let inner = StubTransport()
        let transport = GuardedTransport(allowedOrigin: origin, wrapping: inner)
        _ = try? await transport.send(URLRequest(url: URL(string: url)!))
        return inner.requests.count
    }

    @Test("lets requests through to the named mock only")
    func allowsMock() async throws {
        #expect(try await send(to: "http://127.0.0.1:5050/api/", allowing: "http://127.0.0.1:5050") == 1)
    }

    @Test(
        "blocks every other destination",
        arguments: [
            ("http://ha.invalid:8123/api/", "http://127.0.0.1:5050"),
            ("http://127.0.0.1:8123/api/", "http://127.0.0.1:5050"),
            ("https://127.0.0.1:5050/api/", "http://127.0.0.1:5050"),
            ("http://127.0.0.1:5050/api/", nil),
            ("http://127.0.0.1:5050/api/", ""),
            // A live address must not be usable as the "mock", even when someone names it.
            ("http://ha.invalid:8123/api/", "http://ha.invalid:8123"),
            ("http://192.0.2.5:5050/api/", "http://192.0.2.5:5050"),
            // Home Assistant's own port on this Mac may be the real one, or a tunnel to it.
            ("http://127.0.0.1:8123/api/", "http://127.0.0.1:8123"),
        ] as [(String, String?)])
    func blocksOthers(url: String, origin: String?) async throws {
        #expect(try await send(to: url, allowing: origin) == 0)
    }

    @Test("names the blocked destination")
    func reportsDestination() async {
        let transport = GuardedTransport(allowedOrigin: nil, wrapping: StubTransport())
        await #expect(throws: HomeAssistantError.blockedInDevelopment("http://ha.invalid:8123")) {
            try await transport.send(URLRequest(url: URL(string: "http://ha.invalid:8123/api/")!))
        }
    }

    @Test("naming a mock server switches the guard on in every build")
    func guardOnRequest() {
        #expect(DefaultTransport.isGuarded(environment: [DefaultTransport.mockServerVariable: ""], isDebugBuild: false))
        #expect(DefaultTransport.isGuarded(environment: [:], isDebugBuild: true))
        #expect(!DefaultTransport.isGuarded(environment: [:], isDebugBuild: false))
    }

    @Test("test builds get the guarded transport by default")
    func defaultTransportIsGuarded() async {
        await #expect(throws: HomeAssistantError.blockedInDevelopment("http://ha.invalid:8123")) {
            try await DefaultTransport.make(environment: [:])
                .send(URLRequest(url: URL(string: "http://ha.invalid:8123/api/services/light/toggle")!))
        }
    }
}
