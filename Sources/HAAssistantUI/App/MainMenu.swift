import AppKit

/// The app shows no menu bar of its own, but macOS looks up ⌘V, ⌘W and similar keys in the main menu.
/// Without it, an access token could not be pasted.
enum MainMenu {
    static func make(openSettings: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.items = [
            submenu(
                "HA assistant",
                NSMenuItem("Settings…", key: ",", handler: openSettings),
                .separator(),
                NSMenuItem(title: "Quit HA assistant", action: #selector(NSApplication.terminate), keyEquivalent: "q")),
            submenu(
                "Edit",
                NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
                NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"),
                .separator(),
                NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
                // Without (_:) this would be the method that duplicates an object.
                NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
                NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
                NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")),
            submenu(
                "Window",
                NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
                NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")),
        ]
        return menu
    }

    private static func submenu(_ title: String, _ items: NSMenuItem...) -> NSMenuItem {
        let menu = NSMenu(title: title)
        menu.items = items
        let item = NSMenuItem()
        item.submenu = menu
        return item
    }
}
