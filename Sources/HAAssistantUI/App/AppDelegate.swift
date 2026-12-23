import AppKit
import HAAssistantCore

/// Connects model, menu bar item, settings window and file watcher.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
    private var instance: SingleInstance?
    private var statusItem: StatusItemController?
    private var settings: SettingsWindowController?
    private var watcher: ConfigWatcher?

    override public convenience init() {
        self.init(
            model: AppModel(
                store: ConfigStore(fileURL: LaunchOptions().configFile), hotKeys: CarbonHotKeys(),
                loginItem: SystemLoginItem()))
    }

    init(model: AppModel) {
        self.model = model
    }

    /// Runs the app until it quits.
    public static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        instance = SingleInstance(name: LaunchOptions.identifier()) { [weak self] in self?.showSettings() }
        if instance == nil { NSApp.terminate(nil) } else { launch(notifications: FailureNotifier.systemCenter) }
    }

    /// - Parameters:
    ///   - notifications: where to show failures, or nil for sound and icon only.
    ///   - alert: the sound for failures. Unlike notifications, it needs no permission.
    func launch(
        notifications: (any NotificationCenterConnecting)?, alert: @escaping () -> Void = { NSSound.beep() }
    ) {
        let openSettings: () -> Void = { [weak self] in self?.showSettings() }
        NSApp.mainMenu = MainMenu.make(openSettings: openSettings)
        let start = model.start()
        let notifier = notifications.map { FailureNotifier(center: $0, onClick: openSettings) }
        statusItem = StatusItemController(model: model, openSettings: openSettings) { error, shortcut in
            alert()
            notifier?.show(error, of: shortcut)
        }
        watcher = ConfigWatcher(fileURL: model.configFileURL) { [weak self] in self?.model.reload() }
        if watcher == nil { Log.app.error("Changes to the config file will not be noticed.") }
        if start == .firstRun { showSettings() }
    }

    /// Opening the app again is the way in when the menu bar has no room for the icon.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let settings, !settings.finishEditing() else { return .terminateNow }
        settings.show()
        return .terminateCancel
    }

    private func showSettings() {
        let settings = settings ?? makeSettings()
        self.settings = settings
        settings.show()
    }

    /// The only place that brings in real alerts. In a test, one would wait for an answer forever.
    private func makeSettings() -> SettingsWindowController {
        SettingsWindowController(
            model: model, shortcutsPane: ShortcutsPane(model: model) { DiscardAlert.confirm(for: $0) },
            confirmLoss: { DiscardAlert.confirm(after: $0) },
            onClose: { [weak self] in self?.settings = nil })
    }
}
