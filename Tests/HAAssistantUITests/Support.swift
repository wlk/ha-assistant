import AppKit
import Carbon.HIToolbox
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// A key press as AppKit would deliver it. It is only handed to the object under test.
func keyEvent(_ code: Int, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
    try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
}

/// Puts a pane into a window that is never shown, so focus and editing work as in the app.
func window(for pane: NSViewController) -> NSWindow {
    let window = NSWindow(contentViewController: pane)
    window.isReleasedWhenClosed = false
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
    let arrow = String(try #require(UnicodeScalar(NSDownArrowFunctionKey)))
    table.keyDown(
        with: try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
                windowNumber: 0, context: nil, characters: arrow, charactersIgnoringModifiers: arrow,
                isARepeat: false, keyCode: UInt16(kVK_DownArrow))))
}

extension ShortcutsPane {
    /// For tests in which nothing is asked. A question fails the test.
    convenience init(model: AppModel) {
        self.init(model: model) { shortcut in
            Issue.record("Asked about the data of \(shortcut.title)")
            return false
        }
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

final class Counter {
    var value = 0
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
