import Foundation
import HAAssistantCore
import TestSupport
import Testing

/// The app without its windows: config file, engine, client and login item working together.
@MainActor
@Suite("App model")
struct AppModelTests {
    private let folder: TemporaryDirectory
    private let store: ConfigStore
    private let hotKeys = FakeHotKeys()
    private let loginItem = FakeLoginItem()
    private let desk = Shortcut(name: "Desk", keys: "ctrl+l", action: "light.toggle", entityIDs: ["light.desk"])

    init() throws {
        folder = try TemporaryDirectory()
        store = ConfigStore(fileURL: folder.file("config.json"))
    }

    private func model(_ transport: StubTransport = StubTransport()) -> AppModel {
        AppModel(store: store, hotKeys: hotKeys, loginItem: loginItem, transport: transport)
    }

    /// The app after it was opened with this configuration, or for the first time if there is none.
    private func startedModel(
        _ config: AppConfig? = nil, transport: StubTransport = StubTransport()
    ) throws -> AppModel {
        if let config { try store.save(config) }
        let model = model(transport)
        _ = model.start()
        return model
    }

    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: store.fileURL)
    }

    private var savedConfig: AppConfig {
        AppConfig(server: ServerConfig(url: "http://ha.test", token: "secret"), shortcuts: [desk])
    }

    // MARK: Starting

    @Test("the first start writes a default file")
    func firstStart() throws {
        let model = model()
        #expect(model.start() == .firstRun)
        #expect(try store.load() == AppConfig())
        #expect(hotKeys.registered.isEmpty)
    }

    @Test("a broken file is reported and left alone")
    func brokenStart() throws {
        try write("{ oops")
        let model = model()
        #expect(model.start() == .ready)
        #expect(model.configError != nil)
        #expect(try String(contentsOf: store.fileURL, encoding: .utf8) == "{ oops")
    }

    // MARK: Running actions

    @Test("a key press sends the action and records success")
    func pressSendsAction() async throws {
        try store.save(savedConfig)
        let transport = StubTransport()
        let model = model(transport)
        #expect(model.start() == .ready)

        try hotKeys.press("ctrl+l")
        #expect(await eventually { model.lastOutcome != nil })
        #expect(model.lastOutcome?.shortcut == desk)
        #expect(model.lastOutcome?.error == nil)
        #expect(transport.requests.map(\.url?.absoluteString) == ["http://ha.test/api/services/light/toggle"])
    }

    @Test("a failed action is recorded with its reason, and not sent again")
    func failureIsRecorded() async throws {
        let transport = StubTransport(status: 401)
        let model = try startedModel(savedConfig, transport: transport)
        await model.run(desk).value
        #expect(model.lastOutcome?.error == .unauthorized)
        #expect(transport.requests.count == 1)
    }

    @Test("without a token nothing is sent")
    func missingToken() async throws {
        let transport = StubTransport()
        let model = try startedModel(transport: transport)
        await model.run(desk).value
        #expect(model.lastOutcome?.error == .notConfigured)
        #expect(transport.requests.isEmpty)
    }

    // MARK: Changing settings

    @Test("a change is saved and active at once, and keeps edits made to the file in the meantime")
    func updateKeepsExternalEdits() throws {
        let model = model()
        #expect(model.start() == .firstRun)
        try store.save(savedConfig)
        let added = Shortcut(keys: "ctrl+k", action: "light.toggle")
        try model.update { $0.addingShortcut(added) }
        #expect(try store.load() == savedConfig.addingShortcut(added))
        #expect(hotKeys.registered == ["ctrl+l", "ctrl+k"])
    }

    @Test("undoing an edit made to the file is saved, although the app runs with that state already")
    func updateBackToCurrentState() throws {
        let model = try startedModel()
        try store.save(savedConfig)
        try model.update { _ in AppConfig() }
        #expect(try store.load() == AppConfig())
    }

    @Test("a change writes the file again if it was deleted")
    func updateRestoresFile() throws {
        let model = try startedModel(savedConfig)
        try FileManager.default.removeItem(at: store.fileURL)
        try model.update { $0.setting(\.server.timeoutSeconds, to: 3) }
        #expect(try store.load() == savedConfig.setting(\.server.timeoutSeconds, to: 3))
    }

    @Test("a change never overwrites a broken file")
    func updateRefusesBrokenFile() throws {
        let model = try startedModel()
        try write("{ oops")
        #expect(throws: ConfigError.self) { try model.update { $0.addingShortcut(desk) } }
        #expect(try String(contentsOf: store.fileURL, encoding: .utf8) == "{ oops")
        #expect(model.config.shortcuts.isEmpty)
    }

    // MARK: Edits that cannot be saved

    private func rename(to name: String) -> (AppConfig) -> AppConfig {
        { config in config.setting(\.shortcuts, to: config.shortcuts.map { $0.setting(\.name, to: name) }) }
    }

    /// With one edit that could not be saved, because the folder of the file is locked.
    private func modelWithUnsavedEdit() throws -> AppModel {
        let model = try startedModel(savedConfig)
        #expect(!model.hasUnsavedEdits)
        try folder.setLocked(true)
        #expect(throws: ConfigError.self) { try model.update(retryLater: true, rename(to: "Typed")) }
        return model
    }

    @Test("an edit that cannot be saved waits for the next change that can")
    func savesWaitingEdits() throws {
        let model = try modelWithUnsavedEdit()
        #expect(throws: ConfigError.self) {
            try model.update(retryLater: true) { $0.setting(\.server.token, to: "new") }
        }
        #expect(model.hasUnsavedEdits)
        #expect(model.config == savedConfig)
        let edited = rename(to: "Typed")(savedConfig).setting(\.server.token, to: "new")
        #expect(model.editedConfig == edited)

        try folder.setLocked(false)
        try model.update { $0.setting(\.launchAtLogin, to: true) }
        #expect(model.config == edited.setting(\.launchAtLogin, to: true))
        #expect(try store.load() == model.config)
        #expect(!model.hasUnsavedEdits)
        #expect(model.configError == nil)
    }

    @Test("the latest edit wins")
    func orderOfWaitingEdits() throws {
        let model = try modelWithUnsavedEdit()
        try folder.setLocked(false)
        try model.update(rename(to: "Latest"))
        #expect(model.config.shortcuts.map(\.name) == ["Latest"])
    }

    @Test("a change that is not to be tried again is forgotten, the edits before it are not")
    func forgetsOtherChanges() throws {
        let model = try modelWithUnsavedEdit()
        #expect(throws: ConfigError.self) { try model.update { $0.addingShortcut() } }
        #expect(model.editedConfig.shortcuts.map(\.name) == ["Typed"])
    }

    /// Unlocking the folder is enough for macOS to report a change.
    @Test("reading the same file again keeps the edit and the error, for as long as there is an edit")
    func reloadKeepsWaitingEdits() throws {
        let model = try modelWithUnsavedEdit()
        try folder.setLocked(false)
        model.reload()
        #expect(model.hasUnsavedEdits)
        #expect(model.configError != nil)

        model.discardUnsavedEdits()
        #expect(!model.hasUnsavedEdits)
        model.reload()
        #expect(model.configError == nil)
        try model.update { $0 }
        #expect(try store.load() == savedConfig)
    }

    @Test("an edit made to the file wins over one that could not be saved")
    func editedFileWins() throws {
        let model = try modelWithUnsavedEdit()
        try folder.setLocked(false)
        let edited = savedConfig.setting(\.launchAtLogin, to: true)
        try store.save(edited)
        model.reload()
        #expect(model.config == edited)
        #expect(!model.hasUnsavedEdits)
        #expect(model.configError == nil)
    }

    @Test("a repaired file wins as well, even if it is the same as before")
    func repairedFileWins() throws {
        let model = try startedModel(savedConfig)
        try write("{ oops")
        #expect(throws: ConfigError.self) { try model.update(retryLater: true, rename(to: "Typed")) }
        #expect(model.hasUnsavedEdits)
        try store.save(savedConfig)
        model.reload()
        #expect(!model.hasUnsavedEdits)
        #expect(model.configError == nil)
    }

    // MARK: Editing the file by hand

    @Test("an edited file takes effect")
    func reloadAfterEdit() throws {
        let model = model()
        #expect(model.start() == .firstRun)
        try store.save(savedConfig)
        model.reload()
        #expect(model.config == savedConfig)
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    @Test("a change that changes nothing clears the error once the file is repaired")
    func recoveryWithoutChange() throws {
        let model = try startedModel(savedConfig)
        try write("{ oops")
        model.reload()
        try store.save(savedConfig)
        try model.update { $0 }
        #expect(model.configError == nil)
    }

    /// The repaired file can be the same as before the mistake, or a new one.
    @Test("a broken file keeps the last good state until it is repaired", arguments: ["ctrl+l", "ctrl+k"])
    func reload(repairedKeys: String) throws {
        let model = try startedModel(savedConfig)

        try write("{")
        model.reload()
        #expect(model.configError?.localizedDescription.contains("not valid") == true)
        #expect(hotKeys.registered == ["ctrl+l"])

        try store.save(savedConfig.setting(\.shortcuts, to: [desk.setting(\.keys, to: repairedKeys)]))
        model.reload()
        #expect(model.configError == nil)
        #expect(hotKeys.registered == [repairedKeys])
    }

    @Test("a deleted file keeps the current settings")
    func reloadWithoutFile() throws {
        let model = try startedModel(savedConfig)
        try FileManager.default.removeItem(at: store.fileURL)
        model.reload()
        #expect(model.config == savedConfig)
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    // MARK: Observers

    @Test("observers hear about results and about a broken file")
    func observersHearResultsAndErrors() async throws {
        let model = try startedModel(savedConfig)
        let owner = NSObject()
        var count = 0
        model.observe(owner) { count += 1 }

        await model.run(desk).value
        #expect(count == 1)
        try write("{ oops")
        model.reload()
        #expect(count == 2)
    }

    @Test(
        "a pause releases the keys, and observers hear about those that are taken once it ends",
        arguments: [ShortcutEngine.PauseReason.menu, .recording])
    func observersHearLateProblems(reason: ShortcutEngine.PauseReason) throws {
        let model = try startedModel(savedConfig)
        let owner = NSObject()
        var count = 0
        model.observe(owner) { count += 1 }

        model.pause(for: reason)
        #expect(hotKeys.registered.isEmpty)
        model.resume(from: reason)
        #expect(count == 0)
        model.pause(for: reason)
        hotKeys.refused = [try KeyCombo(parsing: "ctrl+l"): .rejected(status: -9878)]
        model.resume(from: reason)
        #expect(count == 1)
        #expect(model.problems == [0: .registrationFailed])
    }

    @Test("observers hear about real changes only, until they are gone")
    func observers() throws {
        let model = try startedModel(savedConfig)

        var owner: NSObject? = NSObject()
        var count = 0
        model.observe(try #require(owner)) { count += 1 }
        model.reload()
        try model.update { $0 }
        #expect(count == 0)
        try model.update { $0.addingShortcut(Shortcut()) }
        #expect(count == 1)

        owner = nil
        try model.update { $0.addingShortcut(Shortcut()) }
        #expect(count == 1)
    }

    // MARK: Launch at login

    @Test("the login item follows the config file")
    func loginItemFollowsConfig() throws {
        let model = try startedModel()
        #expect(loginItem.status == .disabled)
        try model.update { $0.setting(\.launchAtLogin, to: true) }
        #expect(loginItem.status == .enabled)
        try model.update { $0.setting(\.launchAtLogin, to: false) }
        #expect(loginItem.status == .disabled)
    }

    @Test("a refused login item is reported, everything else still works")
    func loginItemRefused() throws {
        loginItem.refuses = true
        let model = try startedModel(savedConfig.setting(\.launchAtLogin, to: true))
        #expect(model.loginItemError != nil)
        #expect(hotKeys.registered == ["ctrl+l"])

        loginItem.refuses = false
        try model.update { $0.setting(\.server.timeoutSeconds, to: 3) }
        #expect(model.loginItemError == nil)
    }
}
