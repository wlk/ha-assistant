import AppKit
import HAAssistantCore

/// Server address, access token, login item and the location of the config file.
final class GeneralPane: NSViewController {
    let addressField = NSTextField()
    let tokenField = NSSecureTextField()
    let loginCheckbox = NSButton(checkboxWithTitle: "Open at login", target: nil, action: nil)
    let connectionNote = SettingsLayout.note()
    let configNote = SettingsLayout.note()
    let addressNote = SettingsLayout.note()
    let loginNote = SettingsLayout.note()

    private let model: AppModel
    /// What the fields were filled with. Tells typed text apart from it when the file changes.
    private var shown = ServerConfig(url: "", token: "")
    private let openURL: (URL) -> Void
    private var check: Task<Void, Never>?

    init(model: AppModel, openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.model = model
        self.openURL = openURL
        super.init(nibName: nil, bundle: nil)
        title = "General"
        model.observe(self) { [weak self] in self?.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override func loadView() {
        addressField.placeholderString = ServerConfig.defaultURL
        tokenField.placeholderString = "Long-lived access token"
        SettingsLayout.configure(addressField, target: self, action: #selector(saveAddress))
        SettingsLayout.configure(tokenField, target: self, action: #selector(saveToken))
        loginCheckbox.target = self
        loginCheckbox.action = #selector(saveLaunchAtLogin)

        let path = NSTextField(labelWithString: (model.configFileURL.path as NSString).abbreviatingWithTildeInPath)
        path.lineBreakMode = .byTruncatingMiddle
        path.isSelectable = true
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let form = SettingsLayout.form([
            ("Server address", addressField),
            ("", addressNote),
            ("Access token", tokenField),
            (
                "",
                NSStackView(views: [
                    NSButton(title: "Test Connection", target: self, action: #selector(testConnection)),
                    NSButton(title: "Create Token…", target: self, action: #selector(createToken)),
                ])
            ),
            ("", connectionNote),
            ("Startup", loginCheckbox),
            ("", loginNote),
            ("Config file", path),
            ("", NSButton(title: "Show in Finder", target: self, action: #selector(showConfigFile))),
            ("", configNote),
        ])
        for field in [addressField, tokenField] {
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        }
        view = SettingsLayout.pane(containing: form)
        connectionNote.show(nil)
        fillIn()
        refresh()
    }

    /// Also while the file cannot be used. An empty field would count as an edit once the cursor has been in it.
    private func fillIn() {
        let config = model.editedConfig
        shown = config.server
        addressField.stringValue = shown.url
        tokenField.stringValue = shown.token
        loginCheckbox.state = config.launchAtLogin ? .on : .off
    }

    private func refresh() {
        guard isViewLoaded else { return }
        configNote.show(SettingsLayout.configMessage(model.configError), tone: .warning)
        // Keep what was typed if it could not be saved.
        if model.configError == nil {
            let server = model.config.server
            let lostEdits = [
                addressField.update(from: shown.url, to: server.url),
                tokenField.update(from: shown.token, to: server.token),
            ]
            if lostEdits.contains(true) { configNote.show(SettingsLayout.lostEditMessage, tone: .warning) }
            shown = server
            loginCheckbox.state = model.config.launchAtLogin ? .on : .off
        }
        showAddressNote()
        loginNote.show(loginMessage, tone: .warning)
    }

    private func showAddressNote() {
        do {
            let address = try ServerAddress(parsing: model.config.server.url)
            addressNote.show(
                address.isEncrypted ? nil : "Not encrypted. Common at home, but use https to connect over the internet."
            )
        } catch {
            addressNote.show(error.localizedDescription, tone: .warning)
        }
    }

    private var loginMessage: String? {
        if let error = model.loginItemError { return error }
        guard model.config.launchAtLogin, model.loginItemStatus == .needsApproval else { return nil }
        return "Allow HA assistant in System Settings > General > Login Items."
    }

    // MARK: Actions

    // A failed save shows up in `configNote`, because the model reports it to its observers.

    @objc private func saveAddress() {
        save(\.server.url, from: addressField)
    }

    @objc private func saveToken() {
        save(\.server.token, from: tokenField)
    }

    /// A field that says what the model knows has nothing to save, even if the file was changed in the meantime.
    private func save(_ setting: WritableKeyPath<AppConfig, String>, from field: NSTextField) {
        let text = field.stringValue
        guard text != model.editedConfig[keyPath: setting] else { return }
        try? model.update(retryLater: true) { $0.setting(setting, to: text) }
    }

    @objc private func saveLaunchAtLogin() {
        let isOn = loginCheckbox.state == .on
        try? model.update(retryLater: true) { $0.setting(\.launchAtLogin, to: isOn) }
    }

    @objc func testConnection() {
        view.window?.makeFirstResponder(nil)
        connectionNote.show("Connecting…")
        check?.cancel()
        check = Task { [weak self, model] in
            let result: (text: String, tone: NSTextField.Tone)
            do throws(HomeAssistantError) {
                let instance = try await model.checkConnection()
                result = ("Connected to \(instance.name), Home Assistant \(instance.version).", .neutral)
            } catch {
                result = (error.localizedDescription, .warning)
            }
            guard !Task.isCancelled else { return }
            self?.connectionNote.show(result.text, tone: result.tone)
        }
    }

    /// Long-lived tokens are created on the security page of the user's Home Assistant profile.
    @objc func createToken() {
        view.window?.makeFirstResponder(nil)
        guard let address = try? ServerAddress(parsing: model.config.server.url) else { return }
        openURL(address.url(path: "/profile/security"))
    }

    @objc private func showConfigFile() {
        NSWorkspace.shared.activateFileViewerSelecting([model.configFileURL])
    }
}
