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

    @Test("a click starts recording and a combination ends it. Both are announced once, so hot keys can rest")
    func records() throws {
        recorder.performClick(nil)
        #expect(recorder.title == "Type shortcut…")
        recorder.start()
        #expect(log.recording == [true])
        #expect(recorder.handle(try keyEvent(kVK_F6, [.control, .option])))
        #expect(log.changes == ["ctrl+opt+f6"])
        #expect(recorder.title == "⌃⌥F6")
        #expect(!recorder.isRecording)
        recorder.stop()
        #expect(log.recording == [true, false])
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

    @Test("sees keys such as ⌘Q before menus do, but only those typed in its own window. Tab leaves the field")
    func interceptsKeys() throws {
        final class KeyWindow: NSWindow {
            var hasKeys = true
            override var isKeyWindow: Bool { hasKeys }
        }
        let window = KeyWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(recorder)
        recorder.start()
        #expect(recorder.intercept(try keyEvent(kVK_Tab, [])) != nil)
        #expect(!recorder.isRecording)

        let keys = [(kVK_ANSI_Q, NSEvent.ModifierFlags.command), (kVK_ANSI_W, .command), (kVK_F6, .control)]
        recorder.start()
        window.hasKeys = false
        for (code, flags) in keys { #expect(recorder.intercept(try keyEvent(code, flags)) != nil) }
        #expect(log.changes.isEmpty)
        window.hasKeys = true
        for (code, flags) in keys {
            recorder.start()
            #expect(recorder.intercept(try keyEvent(code, flags)) == nil)
        }
        #expect(log.changes == ["cmd+q", "cmd+w", "ctrl+f6"])
    }

    @Test("shows text from the file that is not a combination as it is")
    func showsUnknownText() {
        recorder.keys = "ctrl+nope"
        #expect(recorder.title == "ctrl+nope")
    }
}
