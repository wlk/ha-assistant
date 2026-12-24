import Foundation

/// What to hear when an action ends.
///
/// The name of a sound stays as typed, even if this Mac does not have it. The config file may be shared with a Mac
/// that does.
public enum Sound: Equatable, Sendable {
    case silent
    /// The one chosen in System Settings.
    case alert
    /// A file in one of the `Sounds` folders of macOS, without its extension.
    case named(String)

    /// The sound as it can be played here, or nil if there is none of that name.
    /// - Parameter names: the sounds on this Mac.
    public func available(among names: [String]) -> Sound? {
        guard case .named(let name) = self, !names.contains(name) else { return self }
        return names.first { $0.caseInsensitiveCompare(name) == .orderedSame }.map(Sound.named)
    }
}

extension Sound: RawRepresentable, Codable {
    private static let silentKeyword = "none"
    private static let alertKeyword = "alert"

    /// Any text is accepted. Whether there is such a sound depends on the Mac.
    public init(rawValue: String) {
        self =
            switch rawValue.lowercased() {
            case Self.silentKeyword: .silent
            case Self.alertKeyword: .alert
            default: .named(rawValue)
            }
    }

    public var rawValue: String {
        switch self {
        case .silent: Self.silentKeyword
        case .alert: Self.alertKeyword
        case .named(let name): name
        }
    }
}
