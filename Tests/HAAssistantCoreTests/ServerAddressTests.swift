import Foundation
import Testing

@testable import HAAssistantCore

@Suite("Server address")
struct ServerAddressTests {
    @Test(
        "keeps only the origin, whatever was pasted",
        arguments: [
            ("http://homeassistant.local:8123", "http://homeassistant.local:8123"),
            ("http://homeassistant.local:8123/", "http://homeassistant.local:8123"),
            ("  https://ha.example.com/lovelace/0?edit=1#top ", "https://ha.example.com"),
            ("http://192.168.1.5:8123/config", "http://192.168.1.5:8123"),
            ("HTTPS://HA.Example.com", "https://ha.example.com"),
            ("http://[fd00::5]:8123", "http://[fd00::5]:8123"),
            ("http://küche.local:8123", "http://xn--kche-0ra.local:8123"),
            ("http://ha.local:8123/lovelace/küche oben", "http://ha.local:8123"),
        ])
    func normalizes(text: String, origin: String) throws {
        #expect(try ServerAddress(parsing: text).origin == origin)
    }

    @Test(
        "rejects what cannot be a Home Assistant address",
        arguments: [
            "", "   ", "ftp://ha.local", "http://", "http://user:pass@ha.local", "http://ha local", "file:///etc",
            // No guess: http could send the token unencrypted, https would fail in most homes.
            "ha.example.com", "homeassistant.local:8123", "192.168.1.5:8123", "//ha.local",
        ])
    func rejects(text: String) {
        #expect(throws: HomeAssistantError.self) { try ServerAddress(parsing: text) }
    }

    @Test("builds endpoint URLs")
    func endpoints() throws {
        let address = try ServerAddress(parsing: "http://ha.local:8123/lovelace")
        #expect(
            address.url(path: "/api/services/light/toggle").absoluteString
                == "http://ha.local:8123/api/services/light/toggle")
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
