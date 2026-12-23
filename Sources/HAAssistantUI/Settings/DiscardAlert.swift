import AppKit
import HAAssistantCore

/// Asks before data that cannot be saved is thrown away.
enum DiscardAlert {
    static func confirm(for shortcut: Shortcut) -> Bool {
        isDiscard(make(for: shortcut).runModal())
    }

    static func make(for shortcut: Shortcut) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "The data of “\(shortcut.title)” is not valid JSON."
        alert.informativeText = "It cannot be saved. You can correct it, or go back to the last valid data."
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        return alert
    }

    static func isDiscard(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertSecondButtonReturn
    }
}
