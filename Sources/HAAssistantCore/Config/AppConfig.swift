import Foundation

/// Everything the app remembers. Stored as one JSON file.
public struct AppConfig: Equatable, Sendable, CopyUpdating {
    public static let currentVersion = 1

    public let version: Int
    public var server: ServerConfig
    public var launchAtLogin: Bool
    public var shortcuts: [Shortcut]

    public init(
        server: ServerConfig = ServerConfig(),
        launchAtLogin: Bool = false,
        shortcuts: [Shortcut] = []
    ) {
        self.version = Self.currentVersion
        self.server = server
        self.launchAtLogin = launchAtLogin
        self.shortcuts = shortcuts
    }
}

extension AppConfig: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version
        case server
        case launchAtLogin = "launch_at_login"
        case shortcuts
    }

    public init(from decoder: any Decoder) throws {
        // Checked first, because a newer format may well have settings this version does not know.
        let version = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .version)
        if let version, version > Self.currentVersion { throw ConfigError.unsupportedVersion(version) }

        let container = try decoder.strictContainer(keyedBy: CodingKeys.self)
        self.init(
            server: try container.decodeIfPresent(ServerConfig.self, forKey: .server) ?? ServerConfig(),
            launchAtLogin: try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false,
            shortcuts: try container.decodeIfPresent([Shortcut].self, forKey: .shortcuts) ?? []
        )
    }

    public static func decode(from data: Data) throws(ConfigError) -> AppConfig {
        do {
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch let error as ConfigError {
            throw error
        } catch let error as DecodingError {
            throw ConfigError(error)
        } catch {
            throw .invalid(error.localizedDescription)
        }
    }

    /// Indented JSON with a stable key order, so the file is pleasant to edit and to diff.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self) + Data("\n".utf8)
    }
}
