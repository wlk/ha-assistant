import AppKit
import Carbon.HIToolbox
import HAAssistantCore

/// A button that shows a key combination and records a new one when clicked.
///
/// While recording, Escape cancels and Delete removes the combination.
final class ShortcutRecorder: NSButton {
    /// Combination as written in the config file. Empty for none.
    var keys = "" {
        didSet { updateTitle() }
    }
    var onChange: (String) -> Void = { _ in }
    /// Called with true before the first key is read and with false afterwards.
    var onRecording: (Bool) -> Void = { _ in }

    private(set) var isRecording = false
    private var hint: String?
    private var monitor: Any?
    private let isTakenBySystem: (KeyCombo) -> Bool

    init(isTakenBySystem: @escaping (KeyCombo) -> Bool = { SystemShortcuts.contains($0) }) {
        self.isTakenBySystem = isTakenBySystem
        super.init(frame: .zero)
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(toggle)
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override var acceptsFirstResponder: Bool { true }

    override func resignFirstResponder() -> Bool {
        stop()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        stop()
    }

    // MARK: Recording

    @objc private func toggle() {
        if isRecording { stop() } else { start() }
    }

    func start() {
        guard !isRecording else { return }
        window?.makeFirstResponder(self)
        isRecording = true
        hint = nil
        onRecording(true)
        // Sees the keys before menus do, so combinations such as ⌘Q can be recorded.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.intercept(event)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(stop), name: NSWindow.didResignKeyNotification, object: window)
        updateTitle()
    }

    @objc func stop() {
        guard isRecording else { return }
        isRecording = false
        hint = nil
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        onRecording(false)
        updateTitle()
    }

    /// - Returns: nil if the event was used up. Keys typed in another window pass through.
    func intercept(_ event: NSEvent) -> NSEvent? {
        window?.isKeyWindow == true && handle(event) ? nil : event
    }

    /// - Returns: whether the event was used up.
    func handle(_ event: NSEvent) -> Bool {
        guard let combo = KeyCombo(event) else { return true }
        if combo.modifiers.isEmpty {
            switch combo.key.name {
            case "escape":
                stop()
                return true
            case "delete", "forward_delete":
                finish(with: "")
                return true
            case "tab":
                stop()
                return false
            default:
                break
            }
        }
        if !combo.isUsableGlobally {
            reject("Needs ⌃ or ⌘")
        } else if isTakenBySystem(combo) {
            reject("macOS uses \(combo.displayText)")
        } else {
            finish(with: combo.configString)
        }
        return true
    }

    private func finish(with keys: String) {
        self.keys = keys
        stop()
        onChange(keys)
    }

    private func reject(_ reason: String) {
        hint = reason
        updateTitle()
    }

    private func updateTitle() {
        if isRecording {
            title = hint ?? "Type shortcut…"
        } else if keys.isEmpty {
            title = "Record Shortcut"
        } else {
            title = (try? KeyCombo(parsing: keys).displayText) ?? keys
        }
    }
}
