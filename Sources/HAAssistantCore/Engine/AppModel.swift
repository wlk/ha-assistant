import Foundation

/// The state of the running app. The menu and the settings window show it and change it here.
@MainActor
public final class AppModel {
    public enum StartResult: Sendable {
        /// There was no config file yet.
        case firstRun
        case ready
    }

    /// How the most recent action ended.
    public struct Outcome: Equatable, Sendable {
        /// As it was when it ran.
        public let shortcut: Shortcut
        /// nil on success.
        public let error: HomeAssistantError?
        public let date: Date
    }

    private struct Observer {
        weak var owner: AnyObject?
        let notify: @MainActor () -> Void
    }

    /// Always the last valid configuration.
    public private(set) var config = AppConfig()
    /// Set while the file on disk is unusable. The app keeps running with `config`.
    public private(set) var configError: ConfigError?
    /// `config` with the edits that could not be saved yet. This is what the settings window shows.
    public var editedConfig: AppConfig { Self.config(config, with: unsavedEdits) }
    public var hasUnsavedEdits: Bool { !unsavedEdits.isEmpty }
    public private(set) var lastOutcome: Outcome?
    public private(set) var loginItemError: String?

    public var configFileURL: URL { store.fileURL }
    /// Shortcuts that cannot be used, keyed by position.
    public var problems: [Int: ShortcutProblem] { engine.problems }
    public var loginItemStatus: LoginItemStatus { loginItem.status }

    private let store: ConfigStore
    private let hotKeys: any HotKeyRegistering
    private let loginItem: any LoginItemControlling
    private let transport: any HTTPTransport
    private var observers: [Observer] = []
    /// Oldest first. The next change that can be saved takes them along.
    private var unsavedEdits: [(AppConfig) -> AppConfig] = []
    private lazy var engine = ShortcutEngine(hotKeys: hotKeys) { [weak self] shortcut in
        self?.run(shortcut)
    }

    public init(
        store: ConfigStore,
        hotKeys: any HotKeyRegistering,
        loginItem: any LoginItemControlling,
        transport: any HTTPTransport = DefaultTransport.make()
    ) {
        self.store = store
        self.hotKeys = hotKeys
        self.loginItem = loginItem
        self.transport = transport
    }

    /// Calls `notify` after every change for as long as `owner` lives.
    public func observe(_ owner: AnyObject, _ notify: @escaping @MainActor () -> Void) {
        observers = observers + [Observer(owner: owner, notify: notify)]
    }

    // MARK: Configuration

    public func start() -> StartResult {
        do {
            if let saved = try store.load() {
                apply(saved)
                return .ready
            }
            try store.save(config)
        } catch {
            fail(error)
            return .ready
        }
        apply(config)
        return .firstRun
    }

    /// Picks up edits made to the file. They win over edits that could not be saved.
    public func reload() {
        do {
            guard let saved = try store.load(), saved != config || configError != nil else { return }
            // Nobody touched the file. Only the next attempt can tell whether saving works again.
            if saved == config, hasUnsavedEdits, case .unwritable = configError { return }
            unsavedEdits = []
            apply(saved)
        } catch {
            fail(error)
        }
    }

    /// Saves a change and puts it into effect, together with edits that could not be saved before.
    ///
    /// The change is applied to what is in the file now. A file that cannot be read is never replaced,
    /// because it holds somebody's unfinished edit.
    /// - Parameter retryLater: whether a change that cannot be saved waits for the next one that can.
    public func update(
        retryLater: Bool = false, _ change: @escaping (AppConfig) -> AppConfig
    ) throws(ConfigError) {
        let edits = unsavedEdits + [change]
        do {
            let current = try store.load() ?? config
            let changed = Self.config(current, with: edits)
            if changed != current { try store.save(changed) }
            unsavedEdits = []
            if changed != config || configError != nil { apply(changed) }
        } catch {
            if retryLater { unsavedEdits = edits }
            fail(error)
            throw error
        }
    }

    public func discardUnsavedEdits() {
        unsavedEdits = []
    }

    private static func config(_ config: AppConfig, with edits: [(AppConfig) -> AppConfig]) -> AppConfig {
        edits.reduce(config) { config, edit in edit(config) }
    }

    private func apply(_ config: AppConfig) {
        self.config = config
        configError = nil
        engine.apply(config.shortcuts)
        updateLoginItem()
        notifyObservers()
    }

    private func fail(_ error: ConfigError) {
        // Descriptions are private in the log. They can contain text from the file or from a server.
        Log.app.error("Config: \(error.localizedDescription, privacy: .private)")
        configError = error
        notifyObservers()
    }

    private func updateLoginItem() {
        loginItemError = nil
        do {
            switch LoginItemChange(wanted: config.launchAtLogin, status: loginItem.status) {
            case .register: try loginItem.register()
            case .unregister: try loginItem.unregister()
            case nil: break
            }
        } catch {
            Log.app.error("Login item: \(error.localizedDescription, privacy: .public)")
            loginItemError = error.localizedDescription
        }
    }

    // MARK: Actions

    /// Runs a shortcut's action. Every call sends one request, so quick presses all count.
    @discardableResult
    public func run(_ shortcut: Shortcut) -> Task<Void, Never> {
        let server = config.server
        let transport = transport
        return Task {
            do throws(HomeAssistantError) {
                let client = try HomeAssistantClient(server: server, transport: transport)
                try await client.call(ServiceCall(shortcut))
                finish(shortcut, error: nil)
            } catch {
                finish(shortcut, error: error)
            }
        }
    }

    private func finish(_ shortcut: Shortcut, error: HomeAssistantError?) {
        if let error {
            Log.app.error("\(shortcut.action, privacy: .public): \(error.localizedDescription, privacy: .private)")
        } else {
            Log.app.info("\(shortcut.action, privacy: .public): done")
        }
        lastOutcome = Outcome(shortcut: shortcut, error: error, date: .now)
        notifyObservers()
    }

    /// Asks the server who it is. Changes nothing there.
    public func checkConnection() async throws(HomeAssistantError) -> Instance {
        try await HomeAssistantClient(server: config.server, transport: transport).instance()
    }

    /// Names of actions and entities, for suggestions while editing.
    public func loadCatalog() async throws(HomeAssistantError) -> Catalog {
        try await HomeAssistantClient(server: config.server, transport: transport).catalog()
    }

    public func pause(for reason: ShortcutEngine.PauseReason) {
        engine.pause(for: reason)
    }

    public func resume(from reason: ShortcutEngine.PauseReason) {
        let before = problems
        engine.resume(from: reason)
        // Only now macOS was asked for the keys of shortcuts that changed during the pause.
        if problems != before { notifyObservers() }
    }

    private func notifyObservers() {
        observers = observers.filter { $0.owner != nil }
        for observer in observers { observer.notify() }
    }
}
