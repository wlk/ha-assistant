import Foundation
import Testing

@testable import HAAssistantCore

@Suite("Notification settings")
struct NotificationsConfigTests {
    private func decode(_ json: String) throws -> NotificationsConfig {
        try AppConfig.decode(from: Data(#"{"notifications":\#(json)}"#.utf8)).notifications
    }

    @Test("by default, failures are seen and heard, and successes are neither")
    func defaults() throws {
        let config = AppConfig().notifications
        #expect(config.failure == NotificationStyle(showsPopup: true, sound: .alert))
        #expect(config.success == NotificationStyle(showsPopup: false, sound: .silent))
        #expect(try AppConfig.decode(from: Data("{}".utf8)).notifications == config)
    }

    @Test("reads all settings")
    func decodesEverything() throws {
        let config = try decode(
            #"{"failure":{"popup":false,"sound":"none"},"success":{"popup":true,"sound":"Glass"}}"#)
        #expect(config.failure == NotificationStyle(showsPopup: false, sound: .silent))
        #expect(config.success == NotificationStyle(showsPopup: true, sound: .named("Glass")))
    }

    @Test("what is left out keeps its own default, which differs between failure and success")
    func decodesParts() throws {
        let sounds = try decode(#"{"failure":{"sound":"Basso"},"success":{"sound":"Glass"}}"#)
        #expect(sounds.failure == NotificationStyle(showsPopup: true, sound: .named("Basso")))
        #expect(sounds.success == NotificationStyle(showsPopup: false, sound: .named("Glass")))
        let popups = try decode(#"{"failure":{"popup":false},"success":{"popup":true}}"#)
        #expect(popups.failure == NotificationStyle(showsPopup: false, sound: .alert))
        #expect(popups.success == NotificationStyle(showsPopup: true, sound: .silent))
        #expect(try decode(#"{"failure":{}}"#) == NotificationsConfig())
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

    @Test("capital letters make no difference to the two special sounds", arguments: ["none", "None", "NONE"])
    func specialSounds(text: String) {
        #expect(Sound(rawValue: text) == .silent)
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
