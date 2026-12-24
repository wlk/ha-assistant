import Foundation

public enum ConfigError: Error, Equatable {
    /// Not JSON, an unknown setting, or a value of the wrong type. The text says where.
    case invalid(String)
    case unsupportedVersion(Int)
    case unreadable(String)
    case unwritable(String)
}

extension ConfigError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalid(let detail): "The config file is not valid: \(detail)."
        case .unsupportedVersion(let version):
            "The config file uses format version \(version), which this app does not know. Update the app."
        case .unreadable(let detail): "The config file cannot be read: \(detail)"
        case .unwritable(let detail): "The config file cannot be saved: \(detail)"
        }
    }
}

extension ConfigError {
    /// Turns Foundation's decoding errors into one short sentence that names the field.
    init(_ error: DecodingError) {
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            self = .invalid("\(Self.path(context.codingPath)) has the wrong type")
        case .keyNotFound(let key, let context):
            self = .invalid("\(Self.path(context.codingPath + [key])) is missing")
        case .dataCorrupted(let context):
            let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            // Some descriptions end with a period, others do not. The full message adds one.
            self = .invalid(detail?.trimmingCharacters(in: ["."]) ?? "not JSON")
        @unknown default:
            self = .invalid("not JSON")
        }
    }

    /// A setting this app does not know, most likely a typo.
    static func unknownSetting(_ key: any CodingKey, in codingPath: [any CodingKey]) -> ConfigError {
        .invalid("\(path(codingPath + [key])) is not a known setting")
    }

    private static func path(_ codingPath: [any CodingKey]) -> String {
        let path = codingPath.reduce(into: "") { text, key in
            if let index = key.intValue {
                text += "[\(index)]"
            } else {
                text += text.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return path.isEmpty ? "the file" : path
    }
}
