import AppKit
import Carbon.HIToolbox
import TestSupport
import Testing

@testable import HAAssistantCore
@testable import HAAssistantUI

/// A key press as AppKit would deliver it. It is only handed to the object under test.
func keyEvent(_ code: Int, _ flags: NSEvent.ModifierFlags, characters: String = "") throws -> NSEvent {
    try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)))
}

/// Puts a pane into a window that is never shown, so focus and editing work as in the app. Made from the view
/// controller, the window would fit its size to the content first, which takes longer than most tests.
func window(for pane: NSViewController) -> NSWindow {
    let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = pane.view
    return window
}

/// Clicks into a field and replaces its text. The cursor stays in the field.
func startTyping(_ text: String, into field: NSTextField, in window: NSWindow) {
    window.makeFirstResponder(field)
    field.currentEditor()?.selectAll(nil)
    (field.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
}

/// Types and leaves the field.
func type(_ text: String, into field: NSTextField, in window: NSWindow) {
    startTyping(text, into: field, in: window)
    window.makeFirstResponder(nil)
}

/// Moves the selection of a list down by one, the way the keyboard does. Unlike a selection made in code, this
/// asks the delegate first.
///
/// Never post events in tests. That ends the test process early, and `swift test` takes it for a success.
func pressDownArrow(in table: NSTableView) throws {
    let arrow = String(NSEvent.SpecialKey.downArrow.unicodeScalar)
    table.keyDown(with: try keyEvent(kVK_DownArrow, [.function, .numericPad], characters: arrow))
}

extension ShortcutsPane {
    /// For tests in which nothing is asked. A question fails the test.
    convenience init(model: AppModel) {
        self.init(model: model) { shortcut in
            Issue.record("Asked about the data of \(shortcut.title)")
            return false
        }
    }

    /// Clicks the checkbox in front of a shortcut.
    func clickCheckbox(inRow row: Int) throws {
        let checkbox = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSButton)
        checkbox.performClick(nil)
    }
}

extension SettingsWindowController {
    /// For tests in which nothing is asked about unsaved edits. A question fails the test.
    convenience init(model: AppModel, shortcutsPane: ShortcutsPane? = nil, onClose: @escaping () -> Void) {
        self.init(
            model: model, shortcutsPane: shortcutsPane ?? ShortcutsPane(model: model), sounds: FakeSounds(),
            confirmLoss: { error in
                Issue.record("Asked about unsaved edits after \(String(describing: error))")
                return false
            },
            onClose: onClose)
    }
}

/// Stands in for the sounds of macOS, so tests stay quiet.
final class FakeSounds: SoundPlaying {
    var names = ["Glass", "Hero"]
    private(set) var played: [Sound] = []

    func play(_ sound: Sound) {
        played = played + [sound]
    }
}

/// An app model on a temporary config file, with every connection to the outside replaced.
final class ModelFixture {
    let folder: TemporaryDirectory
    let hotKeys = FakeHotKeys()
    let loginItem = FakeLoginItem()
    let transport: StubTransport
    let model: AppModel

    init(_ config: AppConfig = AppConfig(), transport: StubTransport = StubTransport()) throws {
        folder = try TemporaryDirectory()
        self.transport = transport
        let store = ConfigStore(fileURL: folder.file("config.json"))
        try store.save(config)
        model = AppModel(store: store, hotKeys: hotKeys, loginItem: loginItem, transport: transport)
        _ = model.start()
    }

    /// What a restart would load.
    var saved: AppConfig? {
        try? ConfigStore(fileURL: model.configFileURL).load()
    }

    var savedNames: [String]? {
        saved?.shortcuts.map(\.name)
    }

    /// Changes the file the way another program would. The app does not know yet.
    func editFile(_ change: (AppConfig) -> AppConfig) throws {
        try ConfigStore(fileURL: model.configFileURL).save(change(model.config))
    }

    func breakFile() throws {
        try Data("{ oops".utf8).write(to: model.configFileURL)
    }
}

extension AppConfig {
    static let sample = AppConfig(
        server: ServerConfig(url: "http://ha.test:8123", token: "secret"),
        shortcuts: [
            Shortcut(name: "Desk", keys: "ctrl+opt+l", action: "light.toggle", entityIDs: ["light.desk"]),
            Shortcut(name: "Movie", keys: "ctrl+opt+m", action: "scene.turn_on", entityIDs: ["scene.movie"]),
        ])
}

/// The result of running the first shortcut of the sample.
func outcome(_ error: HomeAssistantError?) -> AppModel.Outcome {
    AppModel.Outcome(shortcut: AppConfig.sample.shortcuts[0], error: error, date: .now)
}
