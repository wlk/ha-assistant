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

    @Test("starts with the first shortcut selected")
    func selectsFirst() {
        #expect(pane.table.numberOfRows == 2)
        #expect(pane.editor.nameField.stringValue == "Desk")
        #expect(pane.editor.recorder.keys == "ctrl+opt+l")
        #expect(pane.editor.actionField.stringValue == "light.toggle")
        #expect(pane.editor.entityField.stringValue == "light.desk")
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

    @Test("switching shortcuts shows the other one")
    func switches() {
        pane.select(1)
        #expect(pane.editor.nameField.stringValue == "Movie")
        #expect(pane.editor.recorder.keys == "ctrl+opt+m")
    }

    @Test("adds, then removes")
    func addsAndRemoves() {
        pane.add()
        #expect(savedNames == ["Desk", "Movie", ""])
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

    @Test("removing the last shortcut empties and locks the form")
    func removesLast() {
        pane.removeSelected()
        pane.removeSelected()
        #expect(savedNames == [])
        #expect(pane.editor.shortcut == nil)
        #expect(!pane.editor.nameField.isEnabled)
        #expect(!pane.editor.runButton.isEnabled)
        #expect(!pane.addRemoveControl.isEnabled(forSegment: 1))
    }

    @Test("removing the last one in the list selects the one before")
    func removesAtEnd() {
        pane.select(1)
        pane.removeSelected()
        #expect(pane.table.selectedRow == 0)
        #expect(pane.editor.nameField.stringValue == "Desk")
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
        try fixture.model.update { $0.addingShortcut(Shortcut(name: "Bad", keys: "l", action: "light.toggle")) }
        func warning(_ row: Int) throws -> NSImageView {
            let cell = try #require(pane.table.view(atColumn: 1, row: row, makeIfNecessary: true))
            return try #require(cell.subviews.first?.subviews.compactMap { $0 as? NSImageView }.first)
        }
        #expect(try warning(0).isHidden)
        #expect(try !warning(2).isHidden)
    }

    @Test("adding first saves the field being edited")
    func addSavesOpenField() {
        window.makeFirstResponder(pane.editor.nameField)
        pane.editor.nameField.currentEditor()?.string = "Renamed"
        pane.add()
        #expect(savedNames == ["Renamed", "Movie", ""])
    }

    @Test("an open edit goes to the shortcut it belongs to, not to the one selected next")
    func selectionSavesOpenField() {
        window.makeFirstResponder(pane.editor.nameField)
        pane.editor.nameField.currentEditor()?.string = "Renamed"
        pane.table.selectRowIndexes([1], byExtendingSelection: false)
        window.makeFirstResponder(nil)
        #expect(savedNames == ["Renamed", "Movie"])
        #expect(pane.editor.nameField.stringValue == "Movie")
    }

    @Test("the checkbox switches a shortcut off, also while its name is being typed")
    func togglesEnabled() throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        let checkbox = try #require(pane.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSButton)
        checkbox.performClick(nil)
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
        #expect(fixture.hotKeys.registered == ["ctrl+opt+m"])
        #expect(pane.editor.statusNote.isHidden)
        window.makeFirstResponder(nil)
        #expect(savedNames == ["Typed", "Movie"])
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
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

    @Test("the checkbox leaves broken data and its message alone")
    func togglesWithBrokenData() throws {
        typeData("{broken")
        let checkbox = try #require(pane.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSButton)
        checkbox.performClick(nil)
        #expect(fixture.saved?.shortcuts.map(\.isEnabled) == [false, true])
        #expect(pane.editor.dataView.string == "{broken")
        #expect(pane.editor.statusNote.stringValue.contains("Not valid JSON"))
    }

    @Test("does not run with other data than the form shows")
    func brokenDataBlocksRun() {
        #expect(pane.editor.runButton.isEnabled)
        typeData("{broken")
        #expect(!pane.editor.runButton.isEnabled)

        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = "{}"
        window.makeFirstResponder(nil)
        #expect(pane.editor.runButton.isEnabled)
        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = "{broken"
        pane.editor.runButton.performClick(nil)
        #expect(fixture.model.lastOutcome == nil)
        #expect(fixture.transport.requests.isEmpty)
    }

    @Test("going to another shortcut saves the open edit and shows the other one")
    func selectsNext() throws {
        startTyping("Typed", into: pane.editor.nameField, in: window)
        try pressDownArrow(in: pane.table)
        #expect(savedNames == ["Typed", "Movie"])
        #expect(pane.table.selectedRow == 1)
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
        try pressDownArrow(in: pane.table)
        pane.table.deselectAll(nil)
        pane.table.selectRowIndexes([1], byExtendingSelection: false)
        pane.add()
        pane.select(1)
        #expect(answers.asked == Array(repeating: "Desk", count: 5))
        #expect(savedNames == ["Desk", "Movie"])
        #expect(pane.table.selectedRow == 0)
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

        data.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        data.undoManager?.undo()
        #expect(data.string.isEmpty)
    }

    @Test("undo does not carry over to a shortcut with the same data")
    func undoWithSameData() {
        let data = pane.editor.dataView
        window.makeFirstResponder(data)
        data.insertText(" ", replacementRange: NSRange(location: 0, length: 0))
        data.insertText("", replacementRange: NSRange(location: 0, length: 1))
        #expect(data.undoManager?.canUndo == true)
        pane.select(1)
        window.makeFirstResponder(data)
        #expect(data.undoManager?.canUndo == false)
    }

    @Test("data is typed as is, without typographic quotes")
    func plainQuotes() {
        #expect(!pane.editor.dataView.isAutomaticQuoteSubstitutionEnabled)
        #expect(!pane.editor.dataView.isAutomaticDashSubstitutionEnabled)
    }

    @Test("runs the selected shortcut and shows the result")
    func runsNow() async {
        pane.editor.runButton.performClick(nil)
        #expect(await eventually { pane.editor.statusNote.stringValue == "Done." })
        #expect(fixture.transport.requests.map(\.url?.path) == ["/api/services/light/toggle"])
    }

    @Test("runs what the form shows, including a field that is still being typed in")
    func runSavesInput() async {
        startTyping("light.turn_off", into: pane.editor.actionField, in: window)
        pane.editor.runButton.performClick(nil)
        #expect(await eventually { !fixture.transport.requests.isEmpty })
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

        pane.select(1)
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
