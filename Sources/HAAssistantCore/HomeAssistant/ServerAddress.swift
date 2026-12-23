import Foundation

/// The origin of a Home Assistant server. Paths are dropped, so a dashboard link can be pasted as is.
public struct ServerAddress: Equatable, Sendable {
    private let scheme: String
    private let host: String
    private let port: Int?

    public init(parsing text: String) throws(HomeAssistantError) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            // Without a scheme the address is refused. Guessing http could send the token unencrypted.
            let components = URLComponents(string: trimmed, encodingInvalidCharacters: false),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.encodedHost?.lowercased(), !host.isEmpty,
            components.user == nil, components.password == nil
        else { throw .invalidAddress(trimmed) }

        self.scheme = scheme
        self.host = host
        self.port = components.port
    }

    /// For example `http://homeassistant.local:8123`.
    public var origin: String {
        let suffix = port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(suffix)"
    }

    /// - Parameter path: absolute path made of URL-safe characters.
    public func url(path: String) -> URL {
        guard let url = URL(string: origin + path) else {
            preconditionFailure("Not a valid path: \(path)")
        }
        return url
    }

    public var isEncrypted: Bool {
        scheme == "https"
    }

    /// The server runs on this Mac.
    var isLoopback: Bool {
        ["localhost", "127.0.0.1", "[::1]"].contains(host)
    }

    /// Home Assistant's usual port.
    var isStandardPort: Bool {
        port == 8123
    }
}
