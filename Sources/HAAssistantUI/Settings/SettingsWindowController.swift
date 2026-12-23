import AppKit
import HAAssistantCore

/// The settings window. Created when opened and released when closed, so it costs nothing in between.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let tabs = NSTabViewController()
    private let shortcutsPane: ShortcutsPane
    private let onClose: () -> Void

    init(model: AppModel, shortcutsPane: ShortcutsPane? = nil, onClose: @escaping () -> Void) {
        self.shortcutsPane = shortcutsPane ?? ShortcutsPane(model: model)
        self.onClose = onClose
        tabs.tabStyle = .toolbar
        let panes: [(NSViewController, String)] = [
            (GeneralPane(model: model), "gearshape"), (self.shortcutsPane, "keyboard"),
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
        guard !shortcutsPane.finishEditing() else { return true }
        tabs.selectedTabViewItemIndex = tabs.children.firstIndex(of: shortcutsPane) ?? 0
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finishEditing()
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
