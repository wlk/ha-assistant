/// What macOS says about the app's login item.
public enum LoginItemStatus: Sendable {
    case enabled
    case disabled
    /// Switched off by the user in System Settings. Only the user can switch it back on.
    case needsApproval
    /// Never registered, or not running from an app bundle.
    case unavailable
}

/// The step that brings macOS in line with `launch_at_login` in the config file.
public enum LoginItemChange: Equatable, Sendable {
    case register
    case unregister

    public init?(wanted: Bool, status: LoginItemStatus) {
        switch (wanted, status) {
        case (true, .disabled), (true, .unavailable): self = .register
        case (false, .enabled), (false, .needsApproval): self = .unregister
        case (true, .enabled), (true, .needsApproval), (false, .disabled), (false, .unavailable): return nil
        }
    }
}

/// The app's entry in the system's list of login items.
@MainActor
public protocol LoginItemControlling: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}
