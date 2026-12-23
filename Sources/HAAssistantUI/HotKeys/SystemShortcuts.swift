import Carbon.HIToolbox
import HAAssistantCore

/// Shortcuts macOS uses itself, such as ⌘Space for Spotlight. They never reach an app.
enum SystemShortcuts {
    /// As macOS describes them. Empty if it does not tell.
    static var current: [[String: Any]] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr else { return [] }
        return list?.takeRetainedValue() as? [[String: Any]] ?? []
    }

    static func contains(_ combo: KeyCombo, in entries: [[String: Any]] = current) -> Bool {
        entries.contains { entry in
            guard
                entry[kHISymbolicHotKeyEnabled] as? Bool == true,
                entry[kHISymbolicHotKeyCode] as? Int == Int(combo.key.code),
                let modifiers = entry[kHISymbolicHotKeyModifiers] as? Int
            else { return false }
            // Function and arrow keys always carry the Fn bit. On a letter it means the Globe key, and
            // 🌐F does not stand in the way of any combination this app can register.
            let needsGlobeKey = modifiers & Int(kEventKeyModifierFnMask) != 0 && combo.key.kind == .character
            return !needsGlobeKey && Modifiers(carbon: modifiers) == combo.modifiers
        }
    }
}
