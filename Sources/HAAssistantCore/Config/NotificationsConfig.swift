/// How to tell the user that an action has ended. The icon and the menu show it in any case.
public struct NotificationsConfig: Equatable, Sendable, CopyUpdating {
    public var failure: NotificationStyle
    public var success: NotificationStyle

    /// By default, only failures ask for attention.
    public init(
        failure: NotificationStyle = NotificationStyle(showsPopup: true, sound: .alert),
        success: NotificationStyle = NotificationStyle(showsPopup: false, sound: .silent)
    ) {
        self.failure = failure
        self.success = success
    }

    /// An action without an answer counts as failed, because somebody should have a look.
    public func style(for outcome: AppModel.Outcome) -> NotificationStyle {
        outcome.error == nil ? success : failure
    }
}

public struct NotificationStyle: Equatable, Sendable, CopyUpdating {
    public var showsPopup: Bool
    public var sound: Sound

    public init(showsPopup: Bool, sound: Sound) {
        self.showsPopup = showsPopup
        self.sound = sound
    }
}

extension NotificationsConfig: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case failure
        case success
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.strictContainer(keyedBy: CodingKeys.self)
        let defaults = NotificationsConfig()
        self.init(
            failure: try container.decodeIfPresent(PartialStyle.self, forKey: .failure)?.completed(by: defaults.failure)
                ?? defaults.failure,
            success: try container.decodeIfPresent(PartialStyle.self, forKey: .success)?.completed(by: defaults.success)
                ?? defaults.success
        )
    }
}

extension NotificationStyle: Encodable {
    fileprivate enum CodingKeys: String, CodingKey, CaseIterable {
        case showsPopup = "popup"
        case sound
    }
}

/// A style as it is in the file. Only `NotificationsConfig` knows the defaults for what is missing.
private struct PartialStyle: Decodable {
    let showsPopup: Bool?
    let sound: Sound?

    init(from decoder: any Decoder) throws {
        let container = try decoder.strictContainer(keyedBy: NotificationStyle.CodingKeys.self)
        showsPopup = try container.decodeIfPresent(Bool.self, forKey: .showsPopup)
        sound = try container.decodeIfPresent(Sound.self, forKey: .sound)
    }

    func completed(by defaults: NotificationStyle) -> NotificationStyle {
        NotificationStyle(showsPopup: showsPopup ?? defaults.showsPopup, sound: sound ?? defaults.sound)
    }
}
