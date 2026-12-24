import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: Shortcuts")
struct ShortcutsPaneTests {
    /// Answers for the user when broken data would be lost.
    private final class Answers {
        var discard = true
        var asked: [String] = []
    }

    private let fixture: ModelFixture
    private let answers = Answers()
    private let pane: ShortcutsPane
    private let window: NSWindow

    init() throws {
        fixture = try ModelFixture(.sample)
        let answers = answers
        pane = ShortcutsPane(model: fixture.model) { shortcut in
            answers.asked.append(shortcut.title)
            return answers.discard
        }
        window = HAAssistantUITests.window(for: pane)
    }

    private var savedNames: [String]? {
        fixture.saved?.shortcuts.map(\.name)
    }

    @Test("saves each edited field")
    func savesEdits() throws {
        type("Desk lamp", into: pane.editor.nameField, in: window)
        type("light.turn_on", into: pane.editor.actionField, in: window)
        type("light.desk, light.kitchen", into: pane.editor.entityField, in: window)
        pane.editor.recorder.onChange("ctrl+f6")

        let saved = try #require(fixture.saved?.shortcuts.first)
        #expect(saved.name == "Desk lamp")
        #expect(saved.action == "light.turn_on")
        #expect(saved.entityIDs == ["light.desk", "light.kitchen"])
        #expect(saved.keys == "ctrl+f6")
        #expect(fixture.hotKeys.registered == ["ctrl+f6", "ctrl+opt+m"])
    }

    @Test("adds, after saving the field being edited, then removes")
    func addsAndRemoves() {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        pane.add()
        #expect(savedNames == ["Typed", "Movie", ""])
        #expect(pane.table.selectedRow == 2)
        #expect(pane.editor.nameField.isBeingEdited)
        #expect(pane.editor.nameField.stringValue.isEmpty)
        #expect(pane.editor.statusNote.stringValue == ShortcutProblem.missingKeys.message)

        pane.select(0)
        pane.removeSelected()
        #expect(savedNames == ["Movie", ""])
        #expect(pane.editor.nameField.stringValue == "Movie")
        #expect(fixture.hotKeys.registered == ["ctrl+opt+m"])
    }

    @Test("removing the last one in the list selects the one before. Without any, the form is empty and locked")
    func removesLast() {
        pane.add()
        pane.removeSelected()
        #expect(pane.table.selectedRow == 1)
        #expect(pane.editor.nameField.stringValue == "Movie")

        pane.removeSelected()
        pane.removeSelected()
        #expect(savedNames == [])
        #expect(pane.editor.shortcut == nil)
        #expect(!pane.editor.nameField.isEnabled)
        #expect(!pane.editor.runButton.isEnabled)
        #expect(!pane.addRemoveControl.isEnabled(forSegment: 1))
    }

    @Test("what is being typed goes away with its shortcut and not into the next one")
    func removesWhileTyping() {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        pane.removeSelected()
        window.makeFirstResponder(nil)
        #expect(savedNames == ["Movie"])
        #expect(pane.editor.nameField.stringValue == "Movie")
    }

    @Test("without shortcuts the form is locked")
    func startsEmpty() throws {
        let pane = ShortcutsPane(model: try ModelFixture().model)
        pane.loadViewIfNeeded()
        #expect(!pane.editor.nameField.isEnabled)
        #expect(!pane.editor.dataView.isEditable)
        #expect(!pane.addRemoveControl.isEnabled(forSegment: 1))
    }

    @Test("marks shortcuts that cannot be used, and only those")
    func marksProblems() throws {
        let bad = Shortcut(name: "Bad", keys: "l", action: "light.toggle")
        try fixture.model.update { $0.addingShortcut(bad).addingShortcut() }
        func warning(_ row: Int) throws -> NSImageView {
            let cell = try #require(pane.table.view(atColumn: 1, row: row, makeIfNecessary: true))
            return try #require(cell.subviews.first?.subviews.compactMap { $0 as? NSImageView }.first)
        }
        #expect(try warning(0).isHidden)
        for row in [2, 3] { #expect(try !warning(row).isHidden) }
    }

    @Test("the checkbox switches a shortcut off, and leaves alone broken data and a name that is being typed")
    func togglesEnabled() throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try pane.clickCheckbox(inRow: 0)
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
        #expect(fixture.hotKeys.registered == ["ctrl+opt+m"])
        #expect(pane.editor.statusNote.isHidden)

        typeData("{broken")
        #expect(savedNames == ["Typed", "Movie"])
        for isEnabled in [true, false] {
            try pane.clickCheckbox(inRow: 0)
            #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [isEnabled, true])
            #expect(pane.editor.dataView.string == "{broken")
            #expect(pane.editor.statusNote.stringValue.contains("Not valid JSON"))
        }
    }

    /// Types into the data field and leaves it.
    private func typeData(_ text: String) {
        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = text
        window.makeFirstResponder(nil)
    }

    @Test("saves valid data, keeps broken data in the field and says what is wrong")
    func editsData() {
        let editor = pane.editor
        typeData(#" {"transition":2.0} "#)
        #expect(fixture.saved?.shortcuts.first?.data == ["transition": .integer(2)])
        #expect(editor.statusNote.isHidden)

        typeData(#"{"transition": "#)
        #expect(editor.statusNote.stringValue.contains("Not valid JSON"))
        type("Still broken", into: editor.nameField, in: window)
        #expect(editor.dataView.string == #"{"transition": "#)
        #expect(fixture.saved?.shortcuts.first?.data == ["transition": .integer(2)])

        typeData(#"{"transition": 3}"#)
        #expect(editor.statusNote.isHidden)
        #expect(fixture.saved?.shortcuts.first?.data == ["transition": .integer(3)])
    }

    @Test("does not run with other data than the form shows")
    func brokenDataBlocksRun() {
        #expect(pane.editor.runButton.isEnabled)
        typeData("{broken")
        #expect(!pane.editor.runButton.isEnabled)

        typeData("{}")
        #expect(pane.editor.runButton.isEnabled)
        var runs = 0
        pane.editor.onRun = { _ in runs += 1 }
        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = "{broken"
        pane.editor.runButton.performClick(nil)
        #expect(runs == 0)
    }

    @Test("going to another shortcut saves the open edit where it belongs, and shows the other one")
    func selectsNext() throws {
        // At first the form shows the first one, unlocked.
        #expect(pane.editor.recorder.keys == "ctrl+opt+l")
        #expect(pane.editor.entityField.stringValue == "light.desk")
        #expect(pane.editor.dataView.isEditable)
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try pressDownArrow(in: pane.table)
        #expect(savedNames == ["Typed", "Movie"])
        #expect(pane.table.selectedRow == 1)
        #expect(pane.editor.nameField.stringValue == "Movie")
        #expect(pane.editor.recorder.keys == "ctrl+opt+m")

        // Assistive software may select a row without asking first, as code does.
        pane.select(0)
        startTyping("Again", into: pane.editor.nameField, in: window)
        pane.table.selectRowIndexes([1], byExtendingSelection: false)
        window.makeFirstResponder(nil)
        #expect(savedNames == ["Again", "Movie"])
        #expect(pane.editor.nameField.stringValue == "Movie")
    }

    @Test("selecting none saves the open edit and shows an empty form")
    func selectsNone() throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        pane.table.deselectAll(nil)
        #expect(savedNames == ["Typed", "Movie"])
        #expect(pane.table.selectedRow == -1)
        #expect(pane.editor.nameField.stringValue.isEmpty)
        #expect(!pane.editor.nameField.isEnabled)
    }

    @Test("asks before broken data is lost, and stays if the user wants to correct it")
    func keepsBrokenData() throws {
        answers.discard = false
        typeData("{broken")
        let waysOut: [(String, () throws -> Void)] = [
            ("arrow key", { try pressDownArrow(in: pane.table) }),
            ("no selection", { pane.table.deselectAll(nil) }),
            ("another row", { pane.table.selectRowIndexes([1], byExtendingSelection: false) }),
            ("a new shortcut", { pane.add() }),
            ("selection by the app", { pane.select(1) }),
        ]
        for (way, leave) in waysOut {
            answers.asked = []
            try leave()
            #expect(answers.asked == ["Desk"], "\(way)")
            #expect(pane.table.selectedRow == 0, "\(way)")
        }
        #expect(savedNames == ["Desk", "Movie"])
        #expect(pane.editor.dataView.string == "{broken")
        #expect(window.firstResponder === pane.editor.dataView)
    }

    @Test("only the button that says so discards broken data")
    func discardAlert() throws {
        let alert = DiscardAlert.make(for: AppConfig.sample.shortcuts[0])
        #expect(alert.messageText.contains("Desk"))
        #expect(alert.buttons.map(\.title) == ["Keep Editing", "Discard"])
        let answers = alert.buttons.map { NSApplication.ModalResponse(rawValue: $0.tag) }
        #expect(answers.map(DiscardAlert.isDiscard) == [false, true])
        #expect(!DiscardAlert.isDiscard(.abort))
    }

    @Test("broken data never follows to another shortcut")
    func discardsBrokenData() {
        pane.add()
        // The cursor goes to the name even if it was in no field before.
        #expect(pane.editor.nameField.isBeingEdited)
        typeData("{broken")
        pane.add()
        #expect(answers.asked == ["Untitled shortcut"])
        #expect(savedNames == ["Desk", "Movie", "", ""])
        #expect(pane.editor.dataView.string.isEmpty)
        #expect(pane.editor.dataError == nil)
    }

    @Test("undo takes back typed data, but never reaches into another shortcut")
    func undoStaysWithShortcut() throws {
        let data = pane.editor.dataView
        window.makeFirstResponder(data)
        data.insertText(#"{"a": 1}"#, replacementRange: NSRange(location: 0, length: 0))
        #expect(data.undoManager?.canUndo == true)

        pane.select(1)
        window.makeFirstResponder(data)
        // Undoing here would raise an exception, because the text it refers to is gone.
        #expect(data.undoManager?.canUndo == false)
        #expect(fixture.saved?.shortcuts.map(\.data) == [["a": .integer(1)], [:]])

        pane.add()
        window.makeFirstResponder(data)
        data.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        data.undoManager?.undo()
        #expect(data.string.isEmpty)

        // The next one has the same data, so the text stays as it is. Its steps are forgotten nevertheless.
        #expect(data.undoManager?.canRedo == true)
        pane.select(1)
        #expect(data.undoManager?.canRedo == false)
    }

    @Test("data is typed as is, without typographic quotes")
    func plainQuotes() {
        #expect(!pane.editor.dataView.isAutomaticQuoteSubstitutionEnabled)
        #expect(!pane.editor.dataView.isAutomaticDashSubstitutionEnabled)
    }

    @Test("runs what the form shows, including a field that is still being typed in, and shows the result")
    func runSavesInput() async {
        startTyping("light.turn_off", into: pane.editor.actionField, in: window)
        pane.editor.runButton.performClick(nil)
        #expect(await eventually { pane.editor.statusNote.stringValue == "Done." })
        #expect(fixture.transport.requests.map(\.url?.path) == ["/api/services/light/turn_off"])
    }

    @Test("only a valid action can be run")
    func runNeedsAction() {
        type("nonsense", into: pane.editor.actionField, in: window)
        #expect(!pane.editor.runButton.isEnabled)
        type("light.toggle", into: pane.editor.actionField, in: window)
        #expect(pane.editor.runButton.isEnabled)
    }

    @Test("a result belongs to the shortcut that ran, and is gone once that shortcut was changed")
    func resultIsNotStale() async throws {
        let fixture = try ModelFixture(
            AppConfig.sample.setting(
                \.shortcuts, to: AppConfig.sample.shortcuts.map { $0.setting(\.name, to: "Desk") }),
            transport: StubTransport(status: 500))
        let pane = ShortcutsPane(model: fixture.model)
        let window = HAAssistantUITests.window(for: pane)
        pane.editor.runButton.performClick(nil)
        #expect(await eventually { pane.editor.statusNote.stringValue.hasPrefix("The action failed") })

        // The first selection in this list, made without asking, as assistive software may do it.
        pane.table.selectRowIndexes([1], byExtendingSelection: false)
        #expect(pane.editor.statusNote.isHidden)
        pane.select(0)
        #expect(!pane.editor.statusNote.isHidden)
        type("light.other", into: pane.editor.entityField, in: window)
        #expect(pane.editor.statusNote.isHidden)
    }

    @Test("no hot key fires while a shortcut is being recorded")
    func recordingPauses() {
        pane.editor.recorder.start()
        #expect(fixture.hotKeys.registered.isEmpty)
        pane.editor.recorder.stop()
        #expect(fixture.hotKeys.registered == ["ctrl+opt+l", "ctrl+opt+m"])
    }

    @Test("suggests entities that fit the action")
    func suggestions() {
        pane.editor.offer(Catalog(actions: ["light.toggle", "switch.toggle"], entities: ["light.a", "switch.b"]))
        #expect(pane.editor.actionField.objectValues as? [String] == ["light.toggle", "switch.toggle"])
        #expect(pane.editor.entityField.objectValues as? [String] == ["light.a"])
        type("switch.toggle", into: pane.editor.actionField, in: window)
        #expect(pane.editor.entityField.objectValues as? [String] == ["switch.b"])
        pane.editor.offer(Catalog(actions: ["switch.turn_on"], entities: ["switch.c"]))
        #expect(pane.editor.actionField.objectValues as? [String] == ["switch.turn_on"])
        #expect(pane.editor.entityField.objectValues as? [String] == ["switch.c"])
    }
}
