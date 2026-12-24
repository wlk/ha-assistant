import HAAssistantCore
import UserNotifications

/// The part of `UNUserNotificationCenter` that the app uses. Tests replace it.
protocol NotificationCenterConnecting: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: NotificationCenterConnecting {}

/// Shows how an action ended, also when the menu bar is out of sight.
///
/// macOS asks the user for permission when there is something to show for the first time, and only then. Without
/// permission the sound and the icon have to do.
final class OutcomeNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// nil for an executable without its bundle. macOS ends such a program when it asks for notifications.
    static var systemCenter: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    /// A new notification replaces the one before of the same kind. A success leaves failures alone, because
    /// nobody may have seen them yet.
    private enum Kind: String {
        case failure, success
    }

    private let center: any NotificationCenterConnecting
    private let onClick: () -> Void
    /// The latest of each kind, until it is shown.
    private var waiting: [Kind: UNNotificationRequest] = [:]

    init(center: any NotificationCenterConnecting, onClick: @escaping () -> Void) {
        self.center = center
        self.onClick = onClick
        super.init()
        center.delegate = self
    }

    @discardableResult
    func show(_ outcome: AppModel.Outcome) -> Task<Void, Never> {
        let kind: Kind = outcome.error == nil ? .success : .failure
        let content = UNMutableNotificationContent()
        content.title = outcome.shortcut.title
        content.body = outcome.error?.discreetDescription ?? "Done."
        waiting[kind] = UNNotificationRequest(identifier: kind.rawValue, content: content, trigger: nil)
        return Task { await showWaiting(kind) }
    }

    /// More actions can end while the user decides about permission. The first call that gets a yes shows the
    /// latest result of its kind, and leaves nothing to do for the others.
    private func showWaiting(_ kind: Kind) async {
        do {
            guard try await center.requestAuthorization(options: .alert) else {
                return Log.app.notice("No notification without permission.")
            }
            guard let request = waiting.removeValue(forKey: kind) else { return }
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
