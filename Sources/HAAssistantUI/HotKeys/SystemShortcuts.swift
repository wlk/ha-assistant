import Carbon.HIToolbox
import HAAssistantCore

/// Shortcuts macOS uses itself, such as ⌘Space for Spotlight. They never reach an app.
enum SystemShortcuts {
    /// Asks macOS, which takes a few milliseconds. Empty if it does not tell.
    static var current: Set<KeyCombo> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr else { return [] }
        return combos(in: list?.takeRetainedValue() as? [[String: Any]] ?? [])
    }

    /// - Parameter entries: the shortcuts as macOS describes them.
    static func combos(in entries: [[String: Any]]) -> Set<KeyCombo> {
        let combos = entries.compactMap { entry -> KeyCombo? in
            guard
                entry[kHISymbolicHotKeyEnabled] as? Bool == true,
                let code = entry[kHISymbolicHotKeyCode] as? Int,
                let key = UInt16(exactly: code).flatMap(Key.withCode),
                let modifiers = entry[kHISymbolicHotKeyModifiers] as? Int
            else { return nil }
            // Function and arrow keys always carry the Fn bit. On a letter it means the Globe key, and
            // 🌐F does not stand in the way of any combination this app can register.
            let needsGlobeKey = modifiers & Int(kEventKeyModifierFnMask) != 0 && key.kind == .character
            return needsGlobeKey ? nil : KeyCombo(key: key, modifiers: Modifiers(carbon: modifiers))
        }
        return Set(combos)
    }
}
