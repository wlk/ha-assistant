import Foundation

/// The name of a Home Assistant action, such as `light.toggle`.
struct ActionName: Equatable {
    let domain: String
    let service: String

    /// Both parts end up in a URL path, so only the characters Home Assistant itself allows get through.
    init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).lowercased()
            .split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts.allSatisfy(Slug.isValid) else { return nil }
        self.domain = parts[0]
        self.service = parts[1]
    }
}

enum Slug {
    static func isValid(_ text: String) -> Bool {
        !text.isEmpty
            && text.utf8.allSatisfy { byte in
                (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || byte == UInt8(ascii: "_")
            }
    }
}

enum EntityID {
    /// Home Assistant understands `all` as every entity of the action's domain.
    static func isValid(_ text: String) -> Bool {
        text == "all" || normalized(text) != nil
    }

    /// Entities are named like actions. Home Assistant ignores capitals in both.
    /// - Returns: nil unless the text names a single entity.
    static func normalized(_ text: String) -> String? {
        ActionName(text).map { "\($0.domain).\($0.service)" }
    }
}

/// One request to run an action.
public struct ServiceCall: Equatable, Sendable {
    let domain: String
    let service: String
    let body: [String: JSONValue]

    public init(_ shortcut: Shortcut) throws(HomeAssistantError) {
        guard let action = ActionName(shortcut.action) else { throw .invalidAction(shortcut.action) }
        self.domain = action.domain
        self.service = action.service
        self.body = shortcut.data.merging(Self.target(shortcut.entityIDs)) { _, field in field }
    }

    var path: String {
        "/api/services/\(domain)/\(service)"
    }

    /// The entities this call names one by one, wherever they were written. Safe to use in a URL path.
    var namedEntityIDs: [String] {
        let texts: [String] =
            switch body["entity_id"] {
            case .string(let text): [text]
            case .array(let values): values.compactMap { if case .string(let text) = $0 { text } else { nil } }
            default: []
            }
        return texts.flatMap(Shortcut.parseEntityIDs).compactMap(EntityID.normalized)
    }

    private static func target(_ entityIDs: [String]) -> [String: JSONValue] {
        switch entityIDs.count {
        case 0: [:]
        case 1: ["entity_id": .string(entityIDs[0])]
        default: ["entity_id": .array(entityIDs.map(JSONValue.string))]
        }
    }
}
