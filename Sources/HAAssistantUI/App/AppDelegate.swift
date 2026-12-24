import AppKit
import HAAssistantCore

/// Connects model, menu bar item, settings window and file watcher.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
    private let sounds: any SoundPlaying
    private var instance: SingleInstance?
    private var statusItem: StatusItemController?
    private var settings: SettingsWindowController?
    private var watcher: ConfigWatcher?
    /// Made with the first settings window, because it is useless without one, and not free: macOS adds a symbol to
    /// every command it knows.
    private lazy var mainMenu = MainMenu.make { [weak self] in self?.showSettings() }

    init(model: AppModel, sounds: any SoundPlaying = SystemSounds()) {
        self.model = model
        self.sounds = sounds
    }

    /// Runs the app until it quits.
    public static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate(
            model: AppModel(
                store: ConfigStore(fileURL: LaunchOptions.configFile()), hotKeys: CarbonHotKeys(),
                loginItem: SystemLoginItem()))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        instance = SingleInstance(name: LaunchOptions.identifier()) { [weak self] in self?.showSettings() }
        if instance == nil { NSApp.terminate(nil) } else { launch(notifications: OutcomeNotifier.systemCenter) }
    }

    /// - Parameter notifications: where to show results, or nil for sound and icon only.
    func launch(notifications: (any NotificationCenterConnecting)?) {
        let openSettings: () -> Void = { [weak self] in self?.showSettings() }
        let start = model.start()
        let notifier = notifications.map { OutcomeNotifier(center: $0, onClick: openSettings) }
        statusItem = StatusItemController(model: model, openSettings: openSettings) { [model, sounds] outcome in
            let style = model.config.notifications.style(for: outcome)
            sounds.play(style.sound)
            if style.showsPopup { notifier?.show(outcome) }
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
    func makeSettings() -> SettingsWindowController {
        NSApp.mainMenu = mainMenu
        return SettingsWindowController(
            model: model, shortcutsPane: ShortcutsPane(model: model) { DiscardAlert.confirm(for: $0) }, sounds: sounds,
            confirmLoss: { DiscardAlert.confirm(after: $0) },
            onClose: { [weak self] in self?.settings = nil })
    }
}
