import Testing

@testable import HAAssistantCore

@Suite("Server address")
struct ServerAddressTests {
    @Test(
        "keeps only the origin, whatever was pasted",
        arguments: [
            ("http://ha.test:8123/", "http://ha.test:8123"),
            ("http://ha.test:8123/config", "http://ha.test:8123"),
            ("  https://ha.example.com/lovelace/0?edit=1#top ", "https://ha.example.com"),
            ("HTTPS://HA.Example.com", "https://ha.example.com"),
            ("http://[2001:db8::5]:8123", "http://[2001:db8::5]:8123"),
            ("http://küche.test:8123", "http://xn--kche-0ra.test:8123"),
            ("http://ha.test:8123/lovelace/küche oben", "http://ha.test:8123"),
        ])
    func normalizes(text: String, origin: String) throws {
        #expect(try ServerAddress(parsing: text).origin == origin)
    }

    @Test(
        "rejects what cannot be a Home Assistant address",
        arguments: [
            "", "   ", "ftp://ha.test", "http://", "http://user:pass@ha.test", "http://ha test",
            // No guess: http could send the token unencrypted, https would fail in most homes.
            "ha.example.com", "ha.test:8123", "192.0.2.5:8123", "//ha.test",
        ])
    func rejects(text: String) {
        #expect(throws: HomeAssistantError.self) { try ServerAddress(parsing: text) }
    }

    @Test("knows whether the connection is encrypted")
    func encryption() throws {
        #expect(try ServerAddress(parsing: "https://ha.example.com").isEncrypted)
        #expect(try !ServerAddress(parsing: "http://ha.example.com").isEncrypted)
    }

    @Test(
        "recognizes this Mac",
        arguments: [
            ("http://localhost:1", true), ("http://127.0.0.1:1", true), ("http://[::1]:1", true),
            ("http://ha.invalid", false), ("http://127.0.0.1.invalid", false), ("http://192.0.2.1", false),
        ])
    func loopback(text: String, isLoopback: Bool) throws {
        #expect(try ServerAddress(parsing: text).isLoopback == isLoopback)
    }
}
