import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// Somebody edits the config file while the settings window is open. Whatever happens, no shortcut but the
/// one in the form may change. The app may notice the edit before or after the cursor leaves the field.
@Suite("Settings: Shortcuts, while the file is edited")
struct ShortcutsPaneFileEditTests {
    private let fixture: ModelFixture
    private let pane: ShortcutsPane
    private let window: NSWindow
    private let added = Shortcut(name: "New", keys: "ctrl+f1", action: "a.b")

    init() throws {
        fixture = try ModelFixture(.sample)
        pane = ShortcutsPane(model: fixture.model) { _ in true }
        window = HAAssistantUITests.window(for: pane)
    }

    private var savedNames: [String]? {
        fixture.saved?.shortcuts.map(\.name)
    }

    private func leaveField(noticedFirst: Bool) {
        if noticedFirst { fixture.model.reload() }
        window.makeFirstResponder(nil)
        fixture.model.reload()
    }

    @Test("a shortcut added above: typing goes on, and the edit goes to the right one", arguments: [true, false])
    func addedAbove(noticedFirst: Bool) throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try fixture.editFile { $0.setting(\.shortcuts, to: [added] + $0.shortcuts) }
        if noticedFirst { fixture.model.reload() }
        #expect(pane.editor.nameField.isBeingEdited)
        #expect(pane.table.selectedRow == (noticedFirst ? 1 : 0))
        leaveField(noticedFirst: noticedFirst)
        #expect(savedNames == ["New", "Typed", "Movie"])
        #expect(fixture.saved?.shortcuts.map(\.keys) == ["ctrl+f1", "ctrl+opt+l", "ctrl+opt+m"])
        #expect(pane.table.selectedRow == 1)
        #expect(pane.editor.nameField.stringValue == "Typed")
    }

    @Test("a shortcut added above: data that is being typed goes to the right one", arguments: [true, false])
    func dataField(noticedFirst: Bool) throws {
        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = #"{"a": 1}"#
        try fixture.editFile { $0.setting(\.shortcuts, to: [added] + $0.shortcuts) }
        leaveField(noticedFirst: noticedFirst)
        #expect(fixture.saved?.shortcuts.map(\.data) == [[:], ["a": .integer(1)], [:]])
    }

    @Test(
        "the shown shortcut was deleted: the others stay as they are, and the user is told",
        arguments: [true, false], [true, false])
    func deleted(noticedFirst: Bool, isTypingData: Bool) throws {
        if isTypingData {
            window.makeFirstResponder(pane.editor.dataView)
            pane.editor.dataView.string = #"{"a": 1}"#
        } else {
            startTyping("Typed", into: pane.editor.nameField, in: window)
        }
        try fixture.editFile { $0.setting(\.shortcuts, to: Array($0.shortcuts.dropFirst())) }
        leaveField(noticedFirst: noticedFirst)
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))
        #expect(fixture.saved?.shortcuts == [AppConfig.sample.shortcuts[1]])
        #expect(pane.editor.nameField.stringValue == "Movie")
    }

    @Test("the shown shortcut was changed: the file wins, and the user is told", arguments: [true, false])
    func changed(noticedFirst: Bool) throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try fixture.editFile { config in
            config.setting(\.shortcuts, to: config.shortcuts.map { $0.setting(\.action, to: "light.turn_off") })
        }
        leaveField(noticedFirst: noticedFirst)
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))
        #expect(savedNames == ["Desk", "Movie"])
        #expect(pane.editor.nameField.stringValue == "Desk")
        #expect(pane.editor.actionField.stringValue == "light.turn_off")
    }

    /// The cursor alone, in a field or in the data, is no edit.
    @Test("nothing typed, nothing to report, and the old text never comes back", arguments: [true, false])
    func changedWithoutInput(noticedFirst: Bool) throws {
        // The last edit changes nothing but the name.
        let edits: [(view: NSView, name: String, number: Int)] = [
            (pane.editor.nameField, "First", 1), (pane.editor.dataView, "Second", 2),
            (pane.editor.nameField, "Third", 2),
        ]
        for (view, name, number) in edits {
            window.makeFirstResponder(view)
            let edited = Shortcut(name: name, keys: "ctrl+f1", action: "a.b", data: ["number": .integer(number)])
            try fixture.editFile { $0.setting(\.shortcuts, to: [edited]) }
            leaveField(noticedFirst: noticedFirst)
            #expect(fixture.saved?.shortcuts == [edited])
            #expect(pane.editor.nameField.stringValue == name)
            #expect(pane.editor.input.data == edited.data)
            #expect(pane.editor.statusNote.isHidden)
        }
    }

    @Test("removing and switching off hit the right shortcut, wherever it is by now")
    func movedBeforeAction() throws {
        try fixture.editFile { $0.setting(\.shortcuts, to: [added] + $0.shortcuts) }
        try pane.clickCheckbox(inRow: 1)
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [true, true, false])

        // Desk moves from the second place to the first.
        try fixture.editFile { $0.setting(\.shortcuts, to: $0.shortcuts.dropFirst() + [added]) }
        pane.removeSelected()
        #expect(savedNames == ["Movie", "New"])
    }

    @Test("removing or switching off a shortcut that was just changed in the file does nothing, and says so")
    func changedBeforeAction() throws {
        func rename(to name: String) throws {
            try fixture.editFile { config in
                config.setting(\.shortcuts, to: config.shortcuts.map { $0.setting(\.name, to: name) })
            }
        }
        try rename(to: "First")
        pane.removeSelected()
        #expect(savedNames == ["First", "First"])
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))

        try rename(to: "Second")
        try pane.clickCheckbox(inRow: 1)
        #expect(savedNames == ["Second", "Second"])
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [true, true])
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))
    }

    @Test("the same while an earlier edit waits to be saved")
    func changedWhileLocked() throws {
        try fixture.editFile { config in
            config.setting(\.shortcuts, to: [config.shortcuts[0], config.shortcuts[1].setting(\.name, to: "Edited")])
        }
        try fixture.folder.setLocked(true)
        type("Typed", into: pane.editor.nameField, in: window)
        try pane.clickCheckbox(inRow: 1)
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))
    }

    @Test("a file that is already broken is reported when the settings open")
    func brokenFromTheStart() throws {
        try fixture.breakFile()
        fixture.model.reload()
        let pane = ShortcutsPane(model: fixture.model)
        pane.loadViewIfNeeded()
        #expect(pane.configNote.stringValue.contains("not valid"))
    }

    @Test("a broken file keeps the form, and nothing is written to it")
    func brokenFile() throws {
        try fixture.breakFile()
        type("Typed", into: pane.editor.nameField, in: window)
        pane.add()
        #expect(pane.configNote.stringValue.contains("not valid"))
        #expect(pane.configNote.stringValue.contains("not saved"))
        for index in [1, 0] { pane.select(index) }
        #expect(pane.editor.nameField.stringValue == "Typed")
        #expect(try String(contentsOf: fixture.model.configFileURL, encoding: .utf8) == "{ oops")

        try fixture.editFile { $0 }
        fixture.model.reload()
        #expect(pane.configNote.isHidden)
        #expect(pane.editor.nameField.stringValue == "Desk")
        #expect(pane.editor.statusNote.stringValue.contains("was not saved"))
    }

    @Test("a broken file does not hide how a shortcut ran")
    func resultWhileBroken() async throws {
        try fixture.breakFile()
        fixture.model.reload()
        pane.editor.runButton.performClick(nil)
        #expect(await eventually { pane.editor.statusNote.stringValue == "Done." })
    }

    @Test("an edit that arrives in the file as well is not reported as lost")
    func sameEdit() throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try fixture.editFile { config in
            config.setting(
                \.shortcuts, to: [config.shortcuts[0].setting(\.name, to: "Typed"), config.shortcuts[1]])
        }
        leaveField(noticedFirst: true)
        #expect(savedNames == ["Typed", "Movie"])
        #expect(pane.editor.statusNote.isHidden)
    }
}
