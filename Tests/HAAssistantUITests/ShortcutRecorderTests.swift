import AppKit
import Carbon.HIToolbox
import HAAssistantCore
import Testing

@testable import HAAssistantUI

@Suite("Recording a shortcut")
struct ShortcutRecorderTests {
    private final class Log {
        var changes: [String] = []
        var recording: [Bool] = []
    }

    private let log = Log()
    private let recorder = ShortcutRecorder(isTakenBySystem: { $0.configString == "cmd+space" })
    private let window: NSWindow

    init() {
        let log = log
        recorder.onChange = { log.changes.append($0) }
        recorder.onRecording = { log.recording.append($0) }
        window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 200, height: 60), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(recorder)
    }

    @Test("records a combination and stops")
    func records() throws {
        recorder.start()
        #expect(recorder.title == "Type shortcut…")
        #expect(recorder.handle(try keyEvent(kVK_F6, [.control, .option])))
        #expect(log.changes == ["ctrl+opt+f6"])
        #expect(recorder.title == "⌃⌥F6")
        #expect(!recorder.isRecording)
    }

    @Test("announces start and end once, so hot keys can rest in between")
    func announces() throws {
        recorder.start()
        recorder.start()
        #expect(log.recording == [true])
        _ = recorder.handle(try keyEvent(kVK_F6, .control))
        recorder.stop()
        #expect(log.recording == [true, false])
    }

    @Test("⌘Q and ⌘W are recorded and do not reach the app", arguments: [kVK_ANSI_Q, kVK_ANSI_W])
    func capturesAppShortcuts(code: Int) throws {
        recorder.start()
        #expect(recorder.handle(try keyEvent(code, .command)))
        #expect(log.changes.count == 1)
    }

    @Test("Escape cancels")
    func cancels() throws {
        recorder.keys = "ctrl+f5"
        recorder.start()
        #expect(recorder.handle(try keyEvent(kVK_Escape, [])))
        #expect(!recorder.isRecording)
        #expect(log.changes.isEmpty)
        #expect(recorder.title == "⌃F5")
    }

    @Test("Delete removes the combination", arguments: [kVK_Delete, kVK_ForwardDelete])
    func clears(code: Int) throws {
        recorder.keys = "ctrl+f5"
        recorder.start()
        #expect(recorder.handle(try keyEvent(code, [])))
        #expect(log.changes == [""])
        #expect(recorder.title == "Record Shortcut")
    }

    @Test("Tab leaves the field")
    func tabMovesOn() throws {
        recorder.start()
        #expect(!recorder.handle(try keyEvent(kVK_Tab, [])))
        #expect(!recorder.isRecording)
        #expect(log.changes.isEmpty)
    }

    @Test("explains why keys are not accepted and keeps listening")
    func rejects() throws {
        recorder.start()
        #expect(recorder.handle(try keyEvent(kVK_ANSI_L, .option)))
        #expect(recorder.title == "Needs ⌃ or ⌘")
        #expect(recorder.handle(try keyEvent(kVK_Space, .command)))
        #expect(recorder.title == "macOS uses ⌘Space")
        #expect(recorder.isRecording)
        #expect(recorder.handle(try keyEvent(kVK_CapsLock, [])))
        #expect(log.changes.isEmpty)
    }

    @Test("stops when the focus, the window or the view goes away")
    func stopsWhenLeft() {
        recorder.start()
        window.makeFirstResponder(nil)
        #expect(!recorder.isRecording)

        recorder.start()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(!recorder.isRecording)

        recorder.start()
        recorder.removeFromSuperview()
        #expect(!recorder.isRecording)
        #expect(log.recording == [true, false, true, false, true, false])
    }

    @Test("sees keys before menus do, but only those typed in its own window")
    func interceptsKeys() throws {
        final class KeyWindow: NSWindow {
            var hasKeys = true
            override var isKeyWindow: Bool { hasKeys }
        }
        let window = KeyWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(recorder)
        recorder.start()
        window.hasKeys = false
        #expect(recorder.intercept(try keyEvent(kVK_F6, .control)) != nil)
        #expect(log.changes.isEmpty)
        window.hasKeys = true
        #expect(recorder.intercept(try keyEvent(kVK_F6, .control)) == nil)
        #expect(log.changes == ["ctrl+f6"])

        recorder.start()
        #expect(recorder.intercept(try keyEvent(kVK_Tab, [])) != nil)
    }

    @Test("shows text from the file that is not a combination as it is")
    func showsUnknownText() {
        recorder.keys = "ctrl+nope"
        #expect(recorder.title == "ctrl+nope")
    }
}
