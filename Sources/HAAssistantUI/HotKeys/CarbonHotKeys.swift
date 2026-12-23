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
    private let isTakenBySystem: (KeyCombo) -> Bool

    init(isTakenBySystem: @escaping (KeyCombo) -> Bool = { SystemShortcuts.contains($0) }) {
        self.isTakenBySystem = isTakenBySystem
    }

    func register(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) throws(HotKeyError) {
        guard !isTakenBySystem(combo) else { throw .usedBySystem }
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

    let address = UInt(bitPattern: context)
    let pressed = id
    // Carbon delivers events on the main thread.
    return MainActor.assumeIsolated {
        guard let context = UnsafeRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
        return Unmanaged<CarbonHotKeys>.fromOpaque(context).takeUnretainedValue().press(pressed)
    }
}
