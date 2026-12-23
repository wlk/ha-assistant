import AppKit
import HAAssistantCore

/// Asks before something that cannot be saved is thrown away.
enum DiscardAlert {
    static func confirm(for shortcut: Shortcut) -> Bool {
        isDiscard(make(for: shortcut).runModal())
    }

    static func confirm(after error: ConfigError?) -> Bool {
        isDiscard(make(after: error).runModal())
    }

    static func make(for shortcut: Shortcut) -> NSAlert {
        make(
            message: "The data of “\(shortcut.title)” is not valid JSON.",
            details: "It cannot be saved. You can correct it, or go back to the last valid data.")
    }

    /// - Parameter error: why the last save failed.
    static func make(after error: ConfigError?) -> NSAlert {
        make(message: "Your last changes are not saved.", details: error?.localizedDescription ?? "")
    }

    private static func make(message: String, details: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = details
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        return alert
    }

    static func isDiscard(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertSecondButtonReturn
    }
}
