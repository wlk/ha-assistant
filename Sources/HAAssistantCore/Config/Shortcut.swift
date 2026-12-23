import Foundation

/// One global shortcut and the Home Assistant action it runs.
///
/// `keys` and `action` stay as typed. A typo then affects this shortcut only, and the text is still
/// there to be corrected. `ShortcutValidator` decides whether the shortcut can be used.
public struct Shortcut: Equatable, Sendable, CopyUpdating {
    public var name: String
    /// For example `ctrl+opt+l`.
    public var keys: String
    /// For example `light.toggle`.
    public var action: String
    public var entityIDs: [String]
    /// Extra fields for the action, for example `{"brightness_pct": 60}`.
    public var data: [String: JSONValue]
    public var isEnabled: Bool

    public init(
        name: String = "",
        keys: String = "",
        action: String = "",
        entityIDs: [String] = [],
        data: [String: JSONValue] = [:],
        isEnabled: Bool = true
    ) {
        self.name = name
        self.keys = keys
        self.action = action
        self.entityIDs = entityIDs
        self.data = data
        self.isEnabled = isEnabled
    }

    /// Name for menus and messages. Falls back to the action so a nameless shortcut stays recognizable.
    public var title: String {
        if !name.isEmpty { return name }
        return action.isEmpty ? "Untitled shortcut" : action
    }

    /// Splits `light.a, light.b` into its parts.
    public static func parseEntityIDs(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension Shortcut: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case keys
        case action
        case entityIDs = "entity_id"
        case data
        case isEnabled = "enabled"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.strictContainer(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            keys: try container.decodeIfPresent(String.self, forKey: .keys) ?? "",
            action: try container.decodeIfPresent(String.self, forKey: .action) ?? "",
            entityIDs: try Self.decodeEntityIDs(from: container),
            data: try container.decodeIfPresent([String: JSONValue].self, forKey: .data) ?? [:],
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        )
    }

    /// Home Assistant accepts a single id, a comma-separated list or an array. So does the config file.
    private static func decodeEntityIDs(from container: KeyedDecodingContainer<CodingKeys>) throws -> [String] {
        if let list = try? container.decodeIfPresent([String].self, forKey: .entityIDs) {
            return list.flatMap(parseEntityIDs)
        }
        return parseEntityIDs(try container.decodeIfPresent(String.self, forKey: .entityIDs) ?? "")
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(keys, forKey: .keys)
        try container.encode(action, forKey: .action)
        if entityIDs.count == 1 {
            try container.encode(entityIDs[0], forKey: .entityIDs)
        } else if !entityIDs.isEmpty {
            try container.encode(entityIDs, forKey: .entityIDs)
        }
        if !data.isEmpty {
            try container.encode(data, forKey: .data)
        }
        try container.encode(isEnabled, forKey: .isEnabled)
    }
}
