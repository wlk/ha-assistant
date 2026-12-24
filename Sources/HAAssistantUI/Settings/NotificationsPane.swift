import AppKit
import HAAssistantCore

/// What happens when an action ends, apart from the icon: a notification, a sound, both or nothing.
final class NotificationsPane: NSViewController {
    let failure: NotificationStyleControls
    let success: NotificationStyleControls
    let configNote = SettingsLayout.note()

    private let model: AppModel

    init(model: AppModel, sounds: any SoundPlaying) {
        self.model = model
        failure = NotificationStyleControls(
            event: "When an action fails", setting: \.notifications.failure, model: model, sounds: sounds)
        success = NotificationStyleControls(
            event: "When an action succeeds", setting: \.notifications.success, model: model, sounds: sounds)
        super.init(nibName: nil, bundle: nil)
        title = "Notifications"
        model.observe(self) { [weak self] in self?.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override func loadView() {
        let permissionNote = SettingsLayout.note()
        let form = SettingsLayout.form(
            failure.rows + success.rows + [("", permissionNote), ("", configNote)])
        for control in [success.popupCheckbox, permissionNote] {
            form.cell(for: control)?.row?.topPadding = SettingsLayout.margin / 2
        }
        for controls in [failure, success] { controls.describeForScreenReaders() }
        view = SettingsLayout.pane(containing: form)
        permissionNote.show(
            "macOS asks for your permission before the first notification. You can change your mind in "
                + "System Settings > Notifications. Sounds need no permission.")
        refresh()
    }

    private func refresh() {
        guard isViewLoaded else { return }
        configNote.show(SettingsLayout.configMessage(model.configError), tone: .warning)
        for controls in [failure, success] { controls.refresh() }
    }
}

/// The controls for one kind of result.
final class NotificationStyleControls: NSObject {
    let popupCheckbox = NSButton(checkboxWithTitle: "Show a notification", target: nil, action: nil)
    let soundMenu = NSPopUpButton()
    let soundNote = SettingsLayout.note()

    private let event: String
    private let setting: WritableKeyPath<AppConfig, NotificationStyle>
    private let model: AppModel
    private let sounds: any SoundPlaying
    /// What the menu offers.
    private var choices: [Sound] = []

    init(
        event: String, setting: WritableKeyPath<AppConfig, NotificationStyle>, model: AppModel,
        sounds: any SoundPlaying
    ) {
        self.event = event
        self.setting = setting
        self.model = model
        self.sounds = sounds
        super.init()
        popupCheckbox.target = self
        popupCheckbox.action = #selector(savePopup)
        soundMenu.target = self
        soundMenu.action = #selector(saveSound)
    }

    var rows: [(label: String, content: NSView)] {
        [(event, popupCheckbox), ("Sound", soundMenu), ("", soundNote)]
    }

    /// The labels of the form are not enough, because "Sound" is there twice. Call this after making the form.
    func describeForScreenReaders() {
        popupCheckbox.setAccessibilityLabel("\(event): \(popupCheckbox.title)")
        soundMenu.setAccessibilityLabel("\(event): Sound")
    }

    /// Includes choices that could not be saved yet.
    func refresh() {
        let style = model.editedConfig[keyPath: setting]
        popupCheckbox.state = style.showsPopup ? .on : .off

        let names = sounds.names
        let available = style.sound.available(among: names)
        offer([.silent, .alert] + names.map(Sound.named) + (available == nil ? [style.sound] : []))
        soundMenu.selectItem(at: soundMenu.indexOfItem(withRepresentedObject: (available ?? style.sound).rawValue))
        soundNote.show(
            available == nil
                ? "This Mac has no sound “\(style.sound.rawValue)”. You hear the alert sound instead." : nil,
            tone: .warning)
    }

    /// Leaves the menu alone if it is right already. It may be open.
    private func offer(_ choices: [Sound]) {
        guard choices != self.choices else { return }
        self.choices = choices
        let items = choices.map { choice in
            let item = NSMenuItem(title: Self.title(of: choice), action: nil, keyEquivalent: "")
            item.representedObject = choice.rawValue
            return item
        }
        let menu = NSMenu()
        menu.items = items.prefix(2) + [.separator()] + items.dropFirst(2)
        soundMenu.menu = menu
    }

    private static func title(of sound: Sound) -> String {
        switch sound {
        case .silent: "None"
        case .alert: "Alert sound"
        case .named(let name): name
        }
    }

    // MARK: Actions

    // A failed save shows up in the note of the pane, because the model reports it to its observers.

    @objc private func savePopup() {
        let isOn = popupCheckbox.state == .on
        try? model.update(retryLater: true) { [setting] in
            $0.setting(setting.appending(path: \.showsPopup), to: isOn)
        }
    }

    /// Also plays the sound, so that it can be chosen by ear.
    @objc private func saveSound() {
        guard let name = soundMenu.selectedItem?.representedObject as? String else { return }
        let sound = Sound(rawValue: name)
        sounds.play(sound)
        try? model.update(retryLater: true) { [setting] in
            $0.setting(setting.appending(path: \.sound), to: sound)
        }
    }
}
