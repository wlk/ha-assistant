import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// For a while nothing can be saved, because the folder of the config file is locked. What was typed by then
/// must not get lost, whatever is done next in the settings window.
@Suite("Settings: edits that cannot be saved")
struct UnsavedEditsTests {
    /// Answers for the user when edits would be lost.
    private final class Answers {
        var discard = false
        var reasons: [ConfigError?] = []
    }

    private let fixture: ModelFixture
    private let controller: SettingsWindowController
    private let window: NSWindow
    private let tabs: NSTabViewController
    private let general: GeneralPane
    private let shortcuts: ShortcutsPane
    private let answers = Answers()

    init() throws {
        fixture = try ModelFixture(.sample)
        shortcuts = ShortcutsPane(model: fixture.model)
        controller = SettingsWindowController(
            model: fixture.model, shortcutsPane: shortcuts, sounds: FakeSounds(),
            confirmLoss: { [answers] reason in
                answers.reasons.append(reason)
                return answers.discard
            },
            onClose: {})
        window = try #require(controller.window)
        tabs = try #require(window.contentViewController as? NSTabViewController)
        general = try #require(tabs.tabViewItems.first?.viewController as? GeneralPane)
    }

    private var savedNames: [String]? {
        fixture.saved?.shortcuts.map(\.name)
    }

    private func typeAddress(_ text: String) {
        tabs.selectedTabViewItemIndex = 0
        type(text, into: general.addressField, in: window)
    }

    private func typeName(_ text: String) {
        tabs.selectedTabViewItemIndex = 1
        type(text, into: shortcuts.editor.nameField, in: window)
    }

    private func expectNoWarning(sourceLocation: SourceLocation = #_sourceLocation) {
        for note in [general.configNote, shortcuts.configNote, shortcuts.editor.statusNote] {
            #expect(note.isHidden, "\(note.stringValue)", sourceLocation: sourceLocation)
        }
        #expect(!fixture.model.hasUnsavedEdits, sourceLocation: sourceLocation)
    }

    @Test("several edits under General are saved together with the next one, also if that is made elsewhere")
    func generalSettings() throws {
        expectNoWarning()
        try fixture.folder.setLocked(true)
        typeAddress("https://typed.test")
        type("new-token", into: general.tokenField, in: window)
        general.loginCheckbox.performClick(nil)
        #expect(general.configNote.stringValue.contains("cannot be saved"))
        #expect(fixture.saved == .sample)

        try fixture.folder.setLocked(false)
        typeName("Typed")
        #expect(savedNames == ["Typed", "Movie"])
        #expect(fixture.saved?.server == ServerConfig(url: "https://typed.test", token: "new-token"))
        #expect(fixture.saved?.launchAtLogin == true)
        #expect(general.addressField.stringValue == "https://typed.test")
        expectNoWarning()
    }

    @Test("typing the old text again takes that edit back, and no other")
    func takenBack() throws {
        try fixture.folder.setLocked(true)
        typeAddress("http://typed.test")
        typeAddress("http://ha.test:8123")
        typeName("Typed")
        typeName("Desk")
        #expect(!fixture.model.hasUnsavedEdits)

        general.loginCheckbox.performClick(nil)
        typeAddress("http://typed.test")
        typeAddress("http://ha.test:8123")

        try fixture.folder.setLocked(false)
        tabs.selectedTabViewItemIndex = 0
        type("new-token", into: general.tokenField, in: window)
        let kept = AppConfig.sample.setting(\.launchAtLogin, to: true)
        #expect(fixture.saved == kept.setting(\.server.token, to: "new-token"))
        expectNoWarning()
    }

    @Test("a shortcut keeps its edit while others are selected and edited")
    func selectingOthers() throws {
        try fixture.folder.setLocked(true)
        typeName("First")
        type("light.kitchen", into: shortcuts.editor.entityField, in: window)
        #expect(shortcuts.configNote.stringValue.contains("cannot be saved"))
        shortcuts.select(1)
        #expect(shortcuts.editor.nameField.stringValue == "Movie")
        typeName("Second")
        shortcuts.select(0)
        #expect(shortcuts.editor.nameField.stringValue == "First")

        try fixture.folder.setLocked(false)
        type("light.turn_on", into: shortcuts.editor.actionField, in: window)
        #expect(savedNames == ["First", "Second"])
        #expect(fixture.saved?.shortcuts.map(\.action) == ["light.turn_on", "scene.turn_on"])
        #expect(fixture.saved?.shortcuts.map(\.entityIDs) == [["light.kitchen"], ["scene.movie"]])
        expectNoWarning()
    }

    @Test("adding a shortcut or switching one off saves the edit as well", arguments: [true, false])
    func otherChanges(isAdding: Bool) throws {
        try fixture.folder.setLocked(true)
        typeName("Typed")
        try fixture.folder.setLocked(false)
        if isAdding {
            shortcuts.add()
            #expect(shortcuts.table.selectedRow == 2)
        } else {
            try shortcuts.clickCheckbox(inRow: 0)
            #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
        }
        #expect(savedNames == (isAdding ? ["Typed", "Movie", ""] : ["Typed", "Movie"]))
    }

    @Test("a shortcut that was switched off in the list stays off when it is edited in the form")
    func switchedOff() throws {
        try fixture.folder.setLocked(true)
        tabs.selectedTabViewItemIndex = 1
        try shortcuts.clickCheckbox(inRow: 0)
        typeName("Typed")
        #expect(shortcuts.editor.shortcut?.isEnabled == false)
        try fixture.folder.setLocked(false)
        #expect(controller.windowShouldClose(window))
        #expect(savedNames == ["Typed", "Movie"])
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
    }

    @Test("a shortcut with such an edit can be removed, but only once that can be saved")
    func removing() throws {
        try fixture.folder.setLocked(true)
        typeName("Typed")
        startTyping("light.typed", into: shortcuts.editor.entityField, in: window)
        shortcuts.removeSelected()
        #expect(shortcuts.editor.nameField.stringValue == "Typed")
        #expect(shortcuts.editor.entityField.stringValue == "light.typed")
        try fixture.folder.setLocked(false)
        typeAddress("http://typed.test")
        #expect(savedNames == ["Typed", "Movie"])
        expectNoWarning()

        try fixture.folder.setLocked(true)
        typeName("Again")
        try fixture.folder.setLocked(false)
        shortcuts.removeSelected()
        #expect(savedNames == ["Movie"])
        #expect(shortcuts.editor.nameField.stringValue == "Movie")
        expectNoWarning()
    }

    @Test("asks before the window closes, each time, and saves nothing that was discarded", arguments: [0, 1])
    func closing(tab: Int) throws {
        tabs.selectedTabViewItemIndex = tab
        try fixture.folder.setLocked(true)
        startTyping("typed", into: tab == 0 ? general.tokenField : shortcuts.editor.nameField, in: window)
        #expect(!controller.windowShouldClose(window))
        #expect(tabs.selectedTabViewItemIndex == tab)
        answers.discard = true
        #expect(controller.windowShouldClose(window))
        #expect(answers.reasons.compactMap(\.self).count == 2)

        try fixture.folder.setLocked(false)
        try fixture.model.update { $0.setting(\.launchAtLogin, to: true) }
        #expect(fixture.saved == AppConfig.sample.setting(\.launchAtLogin, to: true))
    }

    @Test("closing the window saves the open field, and what could not be saved before, without a question")
    func closingSaves() throws {
        startTyping("typed", into: general.tokenField, in: window)
        #expect(controller.windowShouldClose(window))
        #expect(fixture.saved?.server.token == "typed")

        try fixture.folder.setLocked(true)
        typeName("Typed")
        try fixture.folder.setLocked(false)
        #expect(controller.windowShouldClose(window))
        #expect(savedNames == ["Typed", "Movie"])
        #expect(answers.reasons.isEmpty)
    }

    @Test("the question names the reason")
    func question() {
        let alert = DiscardAlert.make(after: .unwritable("Disk full."))
        #expect(alert.messageText == "Your last changes are not saved.")
        #expect(alert.informativeText.contains("Disk full."))
        #expect(alert.buttons.map(\.title) == ["Keep Editing", "Discard"])
    }
}
