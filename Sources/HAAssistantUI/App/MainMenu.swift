import AppKit

/// The app shows no menu bar of its own, but macOS looks up ⌘V, ⌘W and similar keys in the main menu.
/// Without it, an access token could not be pasted.
enum MainMenu {
    static func make(openSettings: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        for submenu in [app(openSettings), edit, window] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }

    private static func app(_ openSettings: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu(title: "HA assistant")
        menu.items = [
            NSMenuItem("Settings…", key: ",", handler: openSettings),
            .separator(),
            NSMenuItem(title: "Quit HA assistant", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
        ]
        return menu
    }

    private static var edit: NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.items = [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"),
            .separator(),
            NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ]
        return menu
    }

    private static var window: NSMenu {
        let menu = NSMenu(title: "Window")
        menu.items = [
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m"),
        ]
        return menu
    }
}
