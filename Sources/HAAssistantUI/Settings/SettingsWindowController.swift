import AppKit
import HAAssistantCore

/// The settings window. Created when opened and released when closed, so it costs nothing in between.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let tabs = NSTabViewController()
    private let model: AppModel
    private let shortcutsPane: ShortcutsPane
    private let confirmLoss: (ConfigError?) -> Bool
    private let onClose: () -> Void

    /// - Parameter confirmLoss: asks whether edits that cannot be saved may be thrown away.
    init(
        model: AppModel, shortcutsPane: ShortcutsPane, sounds: any SoundPlaying,
        confirmLoss: @escaping (ConfigError?) -> Bool, onClose: @escaping () -> Void
    ) {
        self.model = model
        self.confirmLoss = confirmLoss
        self.shortcutsPane = shortcutsPane
        self.onClose = onClose
        tabs.tabStyle = .toolbar
        let panes: [(NSViewController, String)] = [
            (GeneralPane(model: model), "gearshape"), (self.shortcutsPane, "keyboard"),
            (NotificationsPane(model: model, sounds: sounds), "bell"),
        ]
        for (pane, symbol) in panes {
            let item = NSTabViewItem(viewController: pane)
            item.label = pane.title ?? ""
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    func show() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // macOS may refuse to activate the app while another one is in use. The window would then open
        // behind it.
        window?.orderFrontRegardless()
    }

    /// Saves what is being typed. Asks first if it cannot be saved.
    /// - Returns: false if the user wants to go on editing.
    func finishEditing() -> Bool {
        window?.makeFirstResponder(nil)
        guard shortcutsPane.finishEditing() else {
            tabs.selectedTabViewItemIndex = tabs.children.firstIndex(of: shortcutsPane) ?? 0
            return false
        }
        // What could not be saved before may work now.
        guard model.hasUnsavedEdits, (try? model.update { $0 }) == nil else { return true }
        guard confirmLoss(model.configError) else { return false }
        model.discardUnsavedEdits()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finishEditing()
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
