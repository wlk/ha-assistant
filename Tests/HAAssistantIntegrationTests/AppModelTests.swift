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

    @Test("a later start activates the saved shortcuts")
    func laterStart() throws {
        try store.save(savedConfig)
        let model = model()
        #expect(model.start() == .ready)
        #expect(model.config == savedConfig)
        #expect(hotKeys.registered == ["ctrl+l"])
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
        _ = model.start()

        try hotKeys.press("ctrl+l")
        #expect(await eventually { model.lastOutcome != nil })
        #expect(model.lastOutcome?.shortcut == desk)
        #expect(model.lastOutcome?.error == nil)
        #expect(transport.requests.map(\.url?.absoluteString) == ["http://ha.test/api/services/light/toggle"])
    }

    @Test("a failed action is recorded with its reason")
    func failureIsRecorded() async throws {
        try store.save(savedConfig)
        let model = model(StubTransport(status: 401))
        _ = model.start()
        await model.run(desk).value
        #expect(model.lastOutcome?.error == .unauthorized)
    }

    @Test("without a token nothing is sent")
    func missingToken() async throws {
        let transport = StubTransport()
        let model = model(transport)
        _ = model.start()
        await model.run(desk).value
        #expect(model.lastOutcome?.error == .notConfigured)
        #expect(transport.requests.isEmpty)
    }

    @Test("nothing fires while keys are being recorded")
    func pausedWhileRecording() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        model.pause(for: .recording)
        #expect(hotKeys.registered.isEmpty)
        model.resume(from: .recording)
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    // MARK: Changing settings

    @Test("a change is saved and active at once")
    func updateSavesAndApplies() throws {
        let model = model()
        _ = model.start()
        try model.update { $0.addingShortcut(desk) }
        #expect(try store.load()?.shortcuts == [desk])
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    @Test("a change keeps edits made to the file in the meantime")
    func updateKeepsExternalEdits() throws {
        let model = model()
        _ = model.start()
        try store.save(savedConfig)
        try model.update { $0.setting(\.server.timeoutSeconds, to: 3) }
        #expect(try store.load()?.shortcuts == [desk])
        #expect(try store.load()?.server.timeoutSeconds == 3)
    }

    @Test("undoing an edit made to the file is saved, although the app runs with that state already")
    func updateBackToCurrentState() throws {
        let model = model()
        _ = model.start()
        try store.save(savedConfig)
        try model.update { _ in AppConfig() }
        #expect(try store.load() == AppConfig())
    }

    @Test("a change writes the file again if it was deleted")
    func updateRestoresFile() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        try FileManager.default.removeItem(at: store.fileURL)
        try model.update { $0.setting(\.server.timeoutSeconds, to: 3) }
        #expect(try store.load() == savedConfig.setting(\.server.timeoutSeconds, to: 3))
    }

    @Test("a change never overwrites a broken file")
    func updateRefusesBrokenFile() throws {
        let model = model()
        _ = model.start()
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
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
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

    @Test("a discarded edit is never saved")
    func discardsEdits() throws {
        let model = try modelWithUnsavedEdit()
        model.discardUnsavedEdits()
        #expect(!model.hasUnsavedEdits)
        try folder.setLocked(false)
        try model.update { $0.setting(\.launchAtLogin, to: true) }
        #expect(try store.load() == savedConfig.setting(\.launchAtLogin, to: true))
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
        model.reload()
        #expect(model.configError == nil)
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
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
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
        _ = model.start()
        try store.save(savedConfig)
        model.reload()
        #expect(model.config == savedConfig)
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    @Test("bringing back the old text clears the error", arguments: [true, false])
    func recoveryWithoutChange(byReload: Bool) throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        try write("{ oops")
        model.reload()
        try store.save(savedConfig)
        if byReload { model.reload() } else { try model.update { $0 } }
        #expect(model.configError == nil)
    }

    @Test("a broken file keeps the last good state until it is repaired")
    func reload() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()

        try write("{ oops")
        model.reload()
        #expect(model.configError != nil)
        #expect(hotKeys.registered == ["ctrl+l"])

        try store.save(savedConfig.setting(\.shortcuts, to: [desk.setting(\.keys, to: "ctrl+k")]))
        model.reload()
        #expect(model.configError == nil)
        #expect(hotKeys.registered == ["ctrl+k"])
    }

    @Test("a deleted file keeps the current settings")
    func reloadWithoutFile() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        try FileManager.default.removeItem(at: store.fileURL)
        model.reload()
        #expect(model.config == savedConfig)
        #expect(hotKeys.registered == ["ctrl+l"])
    }

    // MARK: Observers

    private final class Owner {}
    private final class Counter { var value = 0 }

    @Test("observers hear about results and about a broken file")
    func observersHearResultsAndErrors() async throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        let owner = Owner()
        let count = Counter()
        model.observe(owner) { count.value += 1 }

        await model.run(desk).value
        #expect(count.value == 1)
        try write("{ oops")
        model.reload()
        #expect(count.value == 2)
    }

    @Test("observers hear about keys that turn out to be taken once a pause ends")
    func observersHearLateProblems() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()
        let owner = Owner()
        let count = Counter()
        model.observe(owner) { count.value += 1 }

        model.pause(for: .menu)
        model.resume(from: .menu)
        #expect(count.value == 0)
        model.pause(for: .menu)
        hotKeys.refused = [try KeyCombo(parsing: "ctrl+l"): .rejected(status: -9878)]
        model.resume(from: .menu)
        #expect(count.value == 1)
        #expect(model.problems == [0: .registrationFailed])
    }

    @Test("observers hear about real changes only, until they are gone")
    func observers() throws {
        try store.save(savedConfig)
        let model = model()
        _ = model.start()

        var owner: Owner? = Owner()
        let count = Counter()
        model.observe(try #require(owner)) { count.value += 1 }
        model.reload()
        try model.update { $0 }
        #expect(count.value == 0)
        try model.update { $0.addingShortcut(Shortcut()) }
        #expect(count.value == 1)

        owner = nil
        try model.update { $0.addingShortcut(Shortcut()) }
        #expect(count.value == 1)
    }

    // MARK: Launch at login

    @Test("the login item follows the config file")
    func loginItemFollowsConfig() throws {
        let model = model()
        _ = model.start()
        #expect(loginItem.status == .disabled)
        try model.update { $0.setting(\.launchAtLogin, to: true) }
        #expect(loginItem.status == .enabled)
        try model.update { $0.setting(\.launchAtLogin, to: false) }
        #expect(loginItem.status == .disabled)
    }

    @Test("a refused login item is reported, everything else still works")
    func loginItemRefused() throws {
        loginItem.refuses = true
        try store.save(savedConfig.setting(\.launchAtLogin, to: true))
        let model = model()
        _ = model.start()
        #expect(model.loginItemError != nil)
        #expect(hotKeys.registered == ["ctrl+l"])

        loginItem.refuses = false
        try model.update { $0.setting(\.server.timeoutSeconds, to: 3) }
        #expect(model.loginItemError == nil)
    }
}
