import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// For a while nothing can be saved, because the folder of the config file is locked. What was typed by then
/// must not get lost, whatever is done next in the settings window.
@Suite("Settings: edits that cannot be saved")
struct UnsavedEditsTests {
    private let fixture: ModelFixture
    private let controller: SettingsWindowController
    private let window: NSWindow
    private let tabs: NSTabViewController
    private let general: GeneralPane
    private let shortcuts: ShortcutsPane
    private let questions = Counter()
    private let discards = Counter()

    init() throws {
        fixture = try ModelFixture(.sample)
        shortcuts = ShortcutsPane(model: fixture.model)
        controller = SettingsWindowController(
            model: fixture.model, shortcutsPane: shortcuts, sounds: FakeSounds(),
            confirmLoss: { [questions, discards] _ in
                questions.value += 1
                return discards.value > 0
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

    private func expectNoWarning() {
        for note in [general.configNote, shortcuts.configNote, shortcuts.editor.statusNote] {
            #expect(note.isHidden, "\(note.stringValue)")
        }
        #expect(!fixture.model.hasUnsavedEdits)
    }

    @Test("several edits to a shortcut are saved together with the next one")
    func sameShortcut() throws {
        try fixture.folder.setLocked(true)
        typeName("Typed")
        type("light.turn_on", into: shortcuts.editor.actionField, in: window)
        #expect(shortcuts.configNote.stringValue.contains("cannot be saved"))
        #expect(shortcuts.editor.nameField.stringValue == "Typed")
        #expect(savedNames == ["Desk", "Movie"])

        try fixture.folder.setLocked(false)
        type("light.kitchen", into: shortcuts.editor.entityField, in: window)
        let saved = try #require(fixture.saved?.shortcuts.first)
        #expect(saved.name == "Typed")
        #expect(saved.action == "light.turn_on")
        #expect(saved.entityIDs == ["light.kitchen"])
        expectNoWarning()
    }

    @Test("so are the settings under General")
    func generalSettings() throws {
        try fixture.folder.setLocked(true)
        typeAddress("http://typed.test")
        general.loginCheckbox.performClick(nil)
        #expect(general.configNote.stringValue.contains("cannot be saved"))
        #expect(fixture.saved == .sample)

        try fixture.folder.setLocked(false)
        type("new-token", into: general.tokenField, in: window)
        #expect(fixture.saved?.server == ServerConfig(url: "http://typed.test", token: "new-token"))
        #expect(fixture.saved?.launchAtLogin == true)
        expectNoWarning()
    }

    @Test("an edit in one pane is saved together with one in the other", arguments: [true, false])
    func acrossPanes(generalFirst: Bool) throws {
        let edits = [{ typeAddress("http://typed.test") }, { typeName("Typed") }]
        let (first, second) = generalFirst ? (edits[0], edits[1]) : (edits[1], edits[0])
        try fixture.folder.setLocked(true)
        first()
        try fixture.folder.setLocked(false)
        second()
        #expect(fixture.saved?.server.url == "http://typed.test")
        #expect(savedNames == ["Typed", "Movie"])
        #expect(general.addressField.stringValue == "http://typed.test")
        #expect(shortcuts.editor.nameField.stringValue == "Typed")
        expectNoWarning()
    }

    @Test("typing the old text again takes the edit back")
    func takenBack() throws {
        try fixture.folder.setLocked(true)
        typeAddress("http://typed.test")
        typeAddress("http://ha.test:8123")
        typeName("Typed")
        typeName("Desk")
        #expect(!fixture.model.hasUnsavedEdits)

        try fixture.folder.setLocked(false)
        tabs.selectedTabViewItemIndex = 0
        type("new-token", into: general.tokenField, in: window)
        #expect(fixture.saved == AppConfig.sample.setting(\.server.token, to: "new-token"))
        expectNoWarning()
    }

    @Test("a shortcut keeps its edit while others are selected and edited")
    func selectingOthers() throws {
        try fixture.folder.setLocked(true)
        typeName("First")
        shortcuts.select(1)
        #expect(shortcuts.editor.nameField.stringValue == "Movie")
        typeName("Second")
        shortcuts.select(0)
        #expect(shortcuts.editor.nameField.stringValue == "First")

        try fixture.folder.setLocked(false)
        type("light.turn_on", into: shortcuts.editor.actionField, in: window)
        #expect(savedNames == ["First", "Second"])
        #expect(fixture.saved?.shortcuts.map(\.action) == ["light.turn_on", "scene.turn_on"])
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
            let checkbox = try #require(shortcuts.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSButton)
            checkbox.performClick(nil)
            #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
        }
        #expect(savedNames == (isAdding ? ["Typed", "Movie", ""] : ["Typed", "Movie"]))
    }

    @Test("a shortcut with such an edit can be removed, but only once that can be saved")
    func removing() throws {
        try fixture.folder.setLocked(true)
        typeName("Typed")
        shortcuts.removeSelected()
        #expect(shortcuts.editor.nameField.stringValue == "Typed")
        try fixture.folder.setLocked(false)
        typeAddress("http://typed.test")
        #expect(savedNames == ["Typed", "Movie"])

        try fixture.folder.setLocked(true)
        typeName("Again")
        try fixture.folder.setLocked(false)
        shortcuts.removeSelected()
        #expect(savedNames == ["Movie"])
        #expect(shortcuts.editor.nameField.stringValue == "Movie")
        expectNoWarning()
    }

    @Test("asks before the window closes, and saves nothing that was discarded", arguments: [0, 1])
    func closing(tab: Int) throws {
        #expect(controller.windowShouldClose(window))
        #expect(questions.value == 0)

        tabs.selectedTabViewItemIndex = tab
        try fixture.folder.setLocked(true)
        startTyping("typed", into: tab == 0 ? general.tokenField : shortcuts.editor.nameField, in: window)
        #expect(!controller.windowShouldClose(window))
        #expect(tabs.selectedTabViewItemIndex == tab)
        discards.value = 1
        #expect(controller.windowShouldClose(window))
        #expect(questions.value == 2)

        try fixture.folder.setLocked(false)
        try fixture.model.update { $0 }
        #expect(fixture.saved == .sample)
    }

    @Test("closing the window tries again before it asks")
    func closingSaves() throws {
        try fixture.folder.setLocked(true)
        typeName("Typed")
        try fixture.folder.setLocked(false)
        #expect(controller.windowShouldClose(window))
        #expect(savedNames == ["Typed", "Movie"])
        #expect(questions.value == 0)
    }

    @Test("the question names the reason")
    func question() {
        let alert = DiscardAlert.make(after: .unwritable("Disk full."))
        #expect(alert.messageText == "Your last changes are not saved.")
        #expect(alert.informativeText.contains("Disk full."))
        #expect(alert.buttons.map(\.title) == ["Keep Editing", "Discard"])
    }
}
