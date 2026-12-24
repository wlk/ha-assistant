import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: Notifications")
struct NotificationsPaneTests {
    private let sounds = FakeSounds()

    private func pane(for fixture: ModelFixture) -> NotificationsPane {
        let pane = NotificationsPane(model: fixture.model, sounds: sounds)
        pane.loadViewIfNeeded()
        return pane
    }

    private func config(failureSound: Sound) -> AppConfig {
        AppConfig.sample.setting(\.notifications.failure.sound, to: failureSound)
    }

    /// Picks an entry the way a click does.
    private func pick(_ title: String, in menu: NSPopUpButton) {
        menu.selectItem(withTitle: title)
        menu.sendAction(menu.action, to: menu.target)
    }

    @Test("shows the configuration")
    func showsConfiguration() throws {
        let success = NotificationStyle(showsPopup: false, sound: .named("Hero"))
        let pane = pane(for: try ModelFixture(AppConfig.sample.setting(\.notifications.success, to: success)))
        #expect(pane.failure.popupCheckbox.state == .on)
        #expect(pane.failure.soundMenu.titleOfSelectedItem == "Alert sound")
        #expect(pane.success.popupCheckbox.state == .off)
        #expect(pane.success.soundMenu.titleOfSelectedItem == "Hero")
        #expect(pane.success.soundMenu.itemTitles == ["None", "Alert sound", "", "Glass", "Hero"])
        #expect(pane.failure.soundNote.isHidden)
        #expect(pane.configNote.isHidden)
        #expect(sounds.played.isEmpty)
    }

    @Test("each checkbox saves its own setting")
    func savesPopups() throws {
        let fixture = try ModelFixture(.sample)
        let pane = pane(for: fixture)
        pane.success.popupCheckbox.performClick(nil)
        #expect(fixture.saved == AppConfig.sample.setting(\.notifications.success.showsPopup, to: true))
        pane.failure.popupCheckbox.performClick(nil)
        #expect(fixture.saved?.notifications.failure == NotificationStyle(showsPopup: false, sound: .alert))
    }

    @Test("a sound is saved and played when it is picked")
    func savesSounds() throws {
        let fixture = try ModelFixture(.sample)
        let pane = pane(for: fixture)
        pick("Glass", in: pane.success.soundMenu)
        #expect(fixture.saved == AppConfig.sample.setting(\.notifications.success.sound, to: .named("Glass")))
        pick("None", in: pane.failure.soundMenu)
        #expect(fixture.saved?.notifications.failure == NotificationStyle(showsPopup: true, sound: .silent))
        #expect(sounds.played == [.named("Glass"), .silent])
    }

    @Test("a sound that this Mac does not have is kept, with a note")
    func missingSound() throws {
        let fixture = try ModelFixture(config(failureSound: .named("Gong")))
        let pane = pane(for: fixture)
        #expect(pane.failure.soundMenu.titleOfSelectedItem == "Gong")
        #expect(pane.failure.soundNote.stringValue.contains("no sound “Gong”"))
        pane.failure.popupCheckbox.performClick(nil)
        #expect(fixture.saved?.notifications.failure.sound == .named("Gong"))

        pick("Glass", in: pane.failure.soundMenu)
        #expect(pane.failure.soundNote.isHidden)
        #expect(!pane.failure.soundMenu.itemTitles.contains("Gong"))
    }

    @Test("notices sounds that come and go while the window is open")
    func changingSounds() throws {
        let fixture = try ModelFixture(config(failureSound: .named("Gong")))
        let pane = pane(for: fixture)
        sounds.names = ["Gong", "Hero"]
        try fixture.model.update { $0.setting(\.notifications.success.sound, to: .named("Glass")) }
        #expect(pane.failure.soundNote.isHidden)
        #expect(pane.failure.soundMenu.itemTitles == ["None", "Alert sound", "", "Gong", "Hero"])
        #expect(pane.success.soundNote.stringValue.contains("no sound “Glass”"))
    }

    @Test("a name with other capital letters in the file is found")
    func spelling() throws {
        let pane = pane(for: try ModelFixture(config(failureSound: .named("glass"))))
        #expect(pane.failure.soundMenu.titleOfSelectedItem == "Glass")
        #expect(pane.failure.soundNote.isHidden)
    }

    @Test("follows edits to the file")
    func followsFile() throws {
        let fixture = try ModelFixture(.sample)
        let pane = pane(for: fixture)
        try fixture.editFile {
            $0.setting(\.notifications.failure, to: .init(showsPopup: false, sound: .named("Hero")))
        }
        fixture.model.reload()
        #expect(pane.failure.popupCheckbox.state == .off)
        #expect(pane.failure.soundMenu.titleOfSelectedItem == "Hero")
    }

    @Test("choices that cannot be saved stay on show and are saved with the next one")
    func unsavedEdits() throws {
        let fixture = try ModelFixture(.sample)
        let pane = pane(for: fixture)
        try fixture.folder.setLocked(true)
        pane.success.popupCheckbox.performClick(nil)
        pick("Hero", in: pane.success.soundMenu)
        #expect(pane.configNote.stringValue.contains("cannot be saved"))
        #expect(pane.success.popupCheckbox.state == .on)
        #expect(pane.success.soundMenu.titleOfSelectedItem == "Hero")
        #expect(fixture.saved == .sample)

        try fixture.folder.setLocked(false)
        pane.failure.popupCheckbox.performClick(nil)
        #expect(fixture.saved?.notifications.success == NotificationStyle(showsPopup: true, sound: .named("Hero")))
        #expect(fixture.saved?.notifications.failure.showsPopup == false)
        #expect(pane.configNote.isHidden)
    }

    @Test("a screen reader can tell the two groups apart")
    func accessibility() throws {
        let pane = pane(for: try ModelFixture(.sample))
        let labels = [
            pane.failure.popupCheckbox, pane.failure.soundMenu, pane.success.popupCheckbox, pane.success.soundMenu,
        ].compactMap { $0.accessibilityLabel() }
        #expect(Set(labels).count == 4)
    }
}
