import Foundation

/// The origin of a Home Assistant server. Paths are dropped, so a dashboard link can be pasted as is.
public struct ServerAddress: Sendable {
    private let scheme: String
    private let host: String
    private let port: Int?

    /// For example `http://homeassistant.local:8123`.
    let origin: String
    /// The server runs on this Mac.
    let isLoopback: Bool
    /// Home Assistant's usual port.
    let isStandardPort: Bool

    public init(parsing text: String) throws(HomeAssistantError) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            // Without a scheme the address is refused. Guessing http could send the token unencrypted.
            let components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.encodedHost?.lowercased(), !host.isEmpty,
            components.user == nil, components.password == nil
        else { throw .invalidAddress(trimmed) }

        self.scheme = scheme
        self.host = host
        self.port = components.port
        self.origin = "\(scheme)://\(host)\(port.map { ":\($0)" } ?? "")"
        self.isLoopback = ["localhost", "127.0.0.1", "[::1]"].contains(host)
        self.isStandardPort = port == 8123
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
}
