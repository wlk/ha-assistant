import Foundation
import HAAssistantCore

/// Makes sure that only one copy of the app runs. Two would both react to every key press, and a toggle would
/// undo itself.
///
/// The first copy claims a name with macOS, which gives it to one process only and frees it when that process
/// ends, even after a crash. Asking which apps are running would not do: copies that start at the same moment
/// see each other, and all of them quit. Like global hot keys, the name belongs to one login
/// session, so every user of the Mac can run a copy.
final class SingleInstance {
    private static let attempts = 3
    private static let sendTimeout: CFTimeInterval = 1

    fileprivate let onOpen: () -> Void
    private var port: CFMessagePort?

    /// - Parameter onOpen: called whenever another copy was started and has given way to this one.
    /// - Returns: nil if another copy is running. That one gets a message.
    init?(name: String, onOpen: @escaping () -> Void) {
        self.onOpen = onOpen
        // The other copy may quit in between. Then the name is free after all.
        for _ in 1...Self.attempts {
            port = claim(name)
            if port != nil { return }
            if let owner = CFMessagePortCreateRemote(nil, name as CFString), Self.wake(owner) { return nil }
        }
        // Nobody has the name, and still macOS refuses it. Not starting at all would be worse.
        Log.app.error("Cannot make sure that only one copy of the app runs.")
    }

    /// - Returns: false if the copy behind the port has quit.
    static func wake(_ owner: CFMessagePort) -> Bool {
        let status = CFMessagePortSendRequest(owner, 0, nil, sendTimeout, 0, nil, nil)
        // After a timeout it is still there, but stuck.
        return status == kCFMessagePortSuccess || status == kCFMessagePortSendTimeout
    }

    private func claim(_ name: String) -> CFMessagePort? {
        var context = CFMessagePortContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        // Also set if this very process has the name already.
        var isRefused: DarwinBoolean = false
        let port = CFMessagePortCreateLocal(nil, name as CFString, handleOpen, &context, &isRefused)
        guard let port, !isRefused.boolValue else { return nil }
        CFMessagePortSetDispatchQueue(port, .main)
        return port
    }

    isolated deinit {
        port.map(CFMessagePortInvalidate)
    }
}

nonisolated private func handleOpen(
    _: CFMessagePort?, _: Int32, _: CFData?, context: UnsafeMutableRawPointer?
) -> Unmanaged<CFData>? {
    let address = UInt(bitPattern: context)
    // The port delivers on the main queue.
    MainActor.assumeIsolated {
        guard let context = UnsafeRawPointer(bitPattern: address) else { return }
        Unmanaged<SingleInstance>.fromOpaque(context).takeUnretainedValue().onOpen()
    }
    return nil
}
