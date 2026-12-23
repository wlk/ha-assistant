import Carbon.HIToolbox

/// Sends the event macOS sends when a hot key is pressed, but only inside this process. Nothing is typed
/// on the computer.
@discardableResult
public func pressHotKey(id: UInt32, signature: OSType) -> OSStatus {
    var event: EventRef?
    CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
    var hotKey = EventHotKeyID(signature: signature, id: id)
    SetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        MemoryLayout<EventHotKeyID>.size, &hotKey)
    return SendEventToEventTarget(event, GetEventDispatcherTarget())
}
