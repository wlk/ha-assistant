/// Where Home Assistant lives and how to sign in.
public struct ServerConfig: Equatable, Sendable, CopyUpdating {
    public static let defaultURL = "http://homeassistant.local:8123"
    // Public because it is the default value of the public initializer below.
    public static let defaultTimeoutSeconds: Double = 10

    public var url: String
    /// Long-lived access token from the Home Assistant profile page.
    public var token: String
    public var timeoutSeconds: Double

    public init(
        url: String = ServerConfig.defaultURL,
        token: String = "",
        timeoutSeconds: Double = ServerConfig.defaultTimeoutSeconds
    ) {
        self.url = url
        self.token = token
        self.timeoutSeconds = timeoutSeconds
    }
}

extension ServerConfig: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case url
        case token
        case timeoutSeconds = "timeout_seconds"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.strictContainer(keyedBy: CodingKeys.self)
        self.init(
            // Not the default address: the token must only go where the file says.
            url: try container.decodeIfPresent(String.self, forKey: .url) ?? "",
            token: try container.decodeIfPresent(String.self, forKey: .token) ?? "",
            timeoutSeconds: try container.decodeIfPresent(Double.self, forKey: .timeoutSeconds)
                ?? Self.defaultTimeoutSeconds
        )
    }
}
