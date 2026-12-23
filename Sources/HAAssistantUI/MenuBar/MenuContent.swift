import AppKit
import HAAssistantCore

/// Builds the items of the menu bar menu from the app's state.
struct MenuContent {
    private static let messageWidth: CGFloat = 260

    let model: AppModel
    let openSettings: () -> Void

    func items() -> [NSMenuItem] {
        shortcutItems + [.separator()] + messageItems + [
            NSMenuItem("Settings…", key: ",", handler: openSettings),
            NSMenuItem("Quit HA assistant", key: "q") { NSApp.terminate(nil) },
        ]
    }

    private var shortcutItems: [NSMenuItem] {
        let enabled = model.config.shortcuts.enumerated().filter(\.element.isEnabled)
        guard !enabled.isEmpty else { return [Self.note("No shortcuts yet")] }
        return enabled.map { index, shortcut in item(for: shortcut, problem: model.problems[index]) }
    }

    private func item(for shortcut: Shortcut, problem: ShortcutProblem?) -> NSMenuItem {
        if let problem {
            let item = Self.note(shortcut.title)
            item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Problem")
            item.toolTip = problem.message
            return item
        }
        let model = model
        let item = NSMenuItem(shortcut.title) { model.run(shortcut) }
        if let combo = try? KeyCombo(parsing: shortcut.keys) {
            let equivalent = combo.menuKeyEquivalent
            // The character already fits the current layout. macOS must not translate it again.
            item.allowsAutomaticKeyEquivalentLocalization = false
            item.keyEquivalent = equivalent.character
            item.keyEquivalentModifierMask = equivalent.flags
        }
        return item
    }

    private var messageItems: [NSMenuItem] {
        guard let message else { return [] }
        return [Self.wrappingNote(message, width: Self.messageWidth), .separator()]
    }

    /// The one thing worth knowing right now.
    var message: String? {
        if let error = model.configError { return error.localizedDescription }
        if model.config.server.token.isEmpty { return HomeAssistantError.notConfigured.localizedDescription }
        guard let outcome = model.lastOutcome else { return nil }
        if let error = outcome.error { return "\(outcome.shortcut.title): \(error.localizedDescription)" }
        return "\(outcome.shortcut.title): done at \(outcome.date.formatted(date: .omitted, time: .shortened))"
    }

    private static func note(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Menu titles do not wrap, and error messages are too long for one line.
    private static func wrappingNote(_ text: String, width: CGFloat) -> NSMenuItem {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = width
        label.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
            label.widthAnchor.constraint(equalToConstant: width),
        ])
        container.frame.size = container.fittingSize

        let item = note(text)
        item.view = container
        return item
    }
}
