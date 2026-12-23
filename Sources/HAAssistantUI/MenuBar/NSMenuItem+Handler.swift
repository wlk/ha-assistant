import AppKit

/// Target of a menu item that runs a closure.
private final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() {
        handler()
    }
}

extension NSMenuItem {
    convenience init(
        _ title: String,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = .command,
        handler: @escaping () -> Void
    ) {
        let action = MenuAction(handler)
        self.init(title: title, action: #selector(MenuAction.run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = action
        // The target is a weak reference. This one keeps it alive as long as the item.
        representedObject = action
    }
}
