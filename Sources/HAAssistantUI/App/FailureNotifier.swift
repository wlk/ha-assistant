import HAAssistantCore
import UserNotifications

/// The part of `UNUserNotificationCenter` that the app uses. Tests replace it.
protocol NotificationCenterConnecting: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: NotificationCenterConnecting {}

/// Shows why an action failed, also when the menu bar is out of sight.
///
/// macOS asks the user for permission when the first action fails, and only then. Without permission the
/// sound and the icon have to do.
final class FailureNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// nil for an executable without its bundle. macOS ends such a program when it asks for notifications.
    static var systemCenter: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    /// The same for all, so that a new failure replaces the one before.
    private static let identifier = "failure"

    private let center: any NotificationCenterConnecting
    private let onClick: () -> Void
    /// The latest failure, until it is shown.
    private var waiting: UNNotificationRequest?

    init(center: any NotificationCenterConnecting, onClick: @escaping () -> Void) {
        self.center = center
        self.onClick = onClick
        super.init()
        center.delegate = self
    }

    @discardableResult
    func show(_ error: HomeAssistantError, of shortcut: Shortcut) -> Task<Void, Never> {
        let content = UNMutableNotificationContent()
        content.title = shortcut.title
        content.body = error.discreetDescription
        waiting = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil)
        return Task { await showWaiting() }
    }

    /// More actions can fail while the user decides about permission. The first call that gets a yes shows the
    /// latest failure, and leaves nothing to do for the others.
    private func showWaiting() async {
        do {
            guard try await center.requestAuthorization(options: .alert) else {
                return Log.app.notice("No notification without permission.")
            }
            guard let request = waiting else { return }
            waiting = nil
            try await center.add(request)
        } catch {
            Log.app.error("Notification: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Without this, macOS shows nothing while the app is in front, for example with the settings window open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
        Task { @MainActor in onClick() }
    }
}
