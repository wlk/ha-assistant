import AppKit
import HAAssistantCore

/// Connects model, menu bar item, settings window and file watcher.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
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
        // Two copies would both react to every key press.
        if isRunningTwice { NSApp.terminate(nil) } else { launch() }
    }

    func launch() {
        NSApp.mainMenu = MainMenu.make { [weak self] in self?.showSettings() }
        let start = model.start()
        statusItem = StatusItemController(model: model) { [weak self] in self?.showSettings() }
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

    private var isRunningTwice: Bool {
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).count > 1
    }
}
