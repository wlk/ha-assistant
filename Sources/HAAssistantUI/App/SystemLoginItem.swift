import Foundation
import HAAssistantCore
import ServiceManagement

/// A copy in a build folder would be replaced or deleted sooner or later.
private struct NotInstalledError: LocalizedError {
    let errorDescription: String? = "Move HA assistant to the Applications folder to open it at login."
}

/// The app's own entry under System Settings > General > Login Items.
final class SystemLoginItem: LoginItemControlling {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .notRegistered: .disabled
        case .requiresApproval: .needsApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    func register() throws {
        guard Self.isInstalled(Bundle.main.bundleURL) else { throw NotInstalledError() }
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    static func isInstalled(_ bundle: URL) -> Bool {
        FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .contains { bundle.path.hasPrefix("\($0.path)/") }
    }
}
