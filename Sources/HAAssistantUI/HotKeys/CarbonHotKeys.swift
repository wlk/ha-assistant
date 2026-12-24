import Carbon.HIToolbox
import HAAssistantCore

/// Global hot keys through Carbon. It is still the only macOS API that reserves a key combination
/// without asking for the Accessibility or Input Monitoring permission.
final class CarbonHotKeys: HotKeyRegistering {
    /// Tells this app's hot keys from others: "HAas".
    static let signature: OSType = 0x4841_6173

    private struct Registration {
        let reference: EventHotKeyRef
        let action: @MainActor () -> Void
    }

    private var registrations: [UInt32: Registration] = [:]
    /// Never reused, so an event that was still queued for a removed hot key finds nothing to run.
    private var lastID: UInt32 = 0
    private var handler: EventHandlerRef?
    private let systemShortcuts: () -> Set<KeyCombo>
    /// The answer of `systemShortcuts` for the current set of hot keys. Asking for each of them would take far
    /// longer than registering them all, and a key pressed in the meantime is lost.
    private var taken: Set<KeyCombo>?

    init(systemShortcuts: @escaping () -> Set<KeyCombo> = { SystemShortcuts.current }) {
        self.systemShortcuts = systemShortcuts
    }

    func register(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) throws(HotKeyError) {
        let taken = taken ?? systemShortcuts()
        self.taken = taken
        guard !taken.contains(combo) else { throw .usedBySystem }
        try installHandler()
        lastID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(combo.key.code), combo.modifiers.carbon, EventHotKeyID(signature: Self.signature, id: lastID),
            GetEventDispatcherTarget(), 0, &reference)
        guard status == noErr, let reference else { throw .rejected(status: status) }
        registrations[lastID] = Registration(reference: reference, action: action)
    }

    func unregisterAll() {
        for registration in registrations.values { UnregisterEventHotKey(registration.reference) }
        registrations = [:]
        taken = nil
    }

    isolated deinit {
        unregisterAll()
        if let handler { RemoveEventHandler(handler) }
    }

    fileprivate func press(_ id: EventHotKeyID) -> OSStatus {
        guard id.signature == Self.signature, let registration = registrations[id.id] else {
            return OSStatus(eventNotHandledErr)
        }
        registration.action()
        return noErr
    }

    private func installHandler() throws(HotKeyError) {
        guard handler == nil else { return }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetEventDispatcherTarget(), handleHotKeyEvent, 1, &event, Unmanaged.passUnretained(self).toOpaque(),
            &handler)
        guard status == noErr else { throw .rejected(status: status) }
    }
}

nonisolated private func handleHotKeyEvent(
    _: EventHandlerCallRef?, event: EventRef?, context: UnsafeMutableRawPointer?
) -> OSStatus {
    var id = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard status == noErr else { return status }
    guard let context else { return OSStatus(eventNotHandledErr) }

    let hotKeys = Unmanaged<CarbonHotKeys>.fromOpaque(context).takeUnretainedValue()
    // Carbon delivers events on the main thread.
    return MainActor.assumeIsolated { [id] in hotKeys.press(id) }
}
