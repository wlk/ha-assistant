import Foundation
import Testing

@testable import HAAssistantCore

@Suite("Notification settings")
struct NotificationsConfigTests {
    private static let failure = NotificationStyle(showsPopup: true, sound: .alert)
    private static let success = NotificationStyle(showsPopup: false, sound: .silent)

    private func decode(_ json: String) throws -> NotificationsConfig {
        try AppConfig.decode(from: Data(#"{"notifications":\#(json)}"#.utf8)).notifications
    }

    @Test(
        "what is left out keeps its default: failures are seen and heard, successes are neither",
        arguments: [
            ("{}", failure, success),
            (#"{"failure":{},"success":{}}"#, failure, success),
            (#"{"failure":{"popup":false}}"#, .init(showsPopup: false, sound: .alert), success),
            (#"{"failure":{"sound":"Basso"}}"#, .init(showsPopup: true, sound: .named("Basso")), success),
            (#"{"failure":{"popup":false,"sound":"none"}}"#, .init(showsPopup: false, sound: .silent), success),
            (#"{"success":{"popup":true}}"#, failure, .init(showsPopup: true, sound: .silent)),
            (#"{"success":{"sound":"Glass"}}"#, failure, .init(showsPopup: false, sound: .named("Glass"))),
        ])
    func decodesParts(json: String, failure: NotificationStyle, success: NotificationStyle) throws {
        #expect(try decode(json) == NotificationsConfig(failure: failure, success: success))
    }

    @Test("writes what it reads")
    func roundTrip() throws {
        let config = AppConfig(
            notifications: NotificationsConfig(
                failure: NotificationStyle(showsPopup: false, sound: .named("Basso")),
                success: NotificationStyle(showsPopup: true, sound: .alert)))
        let data = try config.encoded()
        #expect(try AppConfig.decode(from: data) == config)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""popup" : false"#))
        #expect(text.contains(#""sound" : "Basso""#))
        #expect(text.contains(#""sound" : "alert""#))
        #expect(String(decoding: try AppConfig().encoded(), as: UTF8.self).contains(#""sound" : "none""#))
    }

    @Test(
        "says where a setting is wrong",
        arguments: [
            (#"{"failures":{}}"#, "notifications.failures is not a known setting"),
            (#"{"success":{"sounds":"Glass"}}"#, "notifications.success.sounds is not a known setting"),
            (#"{"failure":{"sound":false}}"#, "notifications.failure.sound has the wrong type"),
            (#"{"success":{"popup":"yes"}}"#, "notifications.success.popup has the wrong type"),
        ])
    func reportsMistakes(json: String, message: String) {
        #expect(throws: ConfigError.invalid(message)) { try decode(json) }
    }

    @Test("capital letters make no difference to the two special sounds")
    func specialSounds() {
        #expect(Sound(rawValue: "NONE") == .silent)
        #expect(Sound(rawValue: "None") == .silent)
        #expect(Sound(rawValue: "Alert") == .alert)
    }

    @Test("a sound is found by its name, and spelled like its file")
    func findsSounds() {
        let names = ["Basso", "Glass"]
        #expect(Sound.named("Glass").available(among: names) == .named("Glass"))
        #expect(Sound.named("glass").available(among: names) == .named("Glass"))
        #expect(Sound.named("Glas").available(among: names) == nil)
        // Exactly this one, if two differ in nothing but capital letters.
        #expect(Sound.named("glass").available(among: ["Glass", "glass"]) == .named("glass"))
        #expect(Sound.silent.available(among: []) == .silent)
        #expect(Sound.alert.available(among: []) == .alert)
    }

    @Test("an action without an answer counts as failed")
    func chooses() {
        let config = NotificationsConfig()
        func style(_ error: HomeAssistantError?) -> NotificationStyle {
            config.style(for: AppModel.Outcome(shortcut: Shortcut(), error: error, date: .now))
        }
        #expect(style(nil) == config.success)
        #expect(style(.unauthorized) == config.failure)
        #expect(style(.noAnswer) == config.failure)
    }
}
