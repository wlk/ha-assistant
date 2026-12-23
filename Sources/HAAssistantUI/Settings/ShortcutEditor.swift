import AppKit
import HAAssistantCore

/// The form for one shortcut. Reports every completed edit as an updated copy.
final class ShortcutEditor: NSViewController, NSTextViewDelegate {
    /// What the form says, whether finished or not.
    struct Input: Equatable {
        let shortcut: Shortcut?
        /// nil if it is not JSON.
        let data: [String: JSONValue]?
    }

    let nameField = NSTextField()
    let recorder = ShortcutRecorder()
    let actionField = NSComboBox()
    let entityField = NSComboBox()
    let dataView = NSTextView()
    let runButton = NSButton(title: "Run Now", target: nil, action: nil)
    let statusNote = SettingsLayout.note()
    let suggestionNote = SettingsLayout.note()

    var onChange: (Shortcut) -> Void = { _ in }
    var onRun: (Shortcut) -> Void = { _ in }

    /// The shortcut with all completed edits.
    private(set) var shortcut: Shortcut?
    /// The shortcut as it was last shown.
    private var original: Shortcut?
    /// Set while the data field holds text that is not JSON. The text stays, the last valid data counts.
    private(set) var dataError: String?
    private var problem: ShortcutProblem?
    private var status: String?
    private var catalog = Catalog(actions: [], entities: [])
    /// Its own one, because the window's outlives the text that the data field held before.
    private let dataUndoManager = UndoManager()
    private var textFields: [NSTextField] { [nameField, actionField, entityField] }

    override func loadView() {
        for (field, placeholder) in [
            (nameField, "Desk lamp"), (actionField, "light.toggle"), (entityField, "light.desk (optional)"),
        ] {
            SettingsLayout.configure(field, target: self, action: #selector(saveFields))
            field.placeholderString = placeholder
        }
        for comboBox in [actionField, entityField] {
            comboBox.completes = true
            comboBox.numberOfVisibleItems = 12
        }
        recorder.onChange = { [weak self] in self?.save(\.keys, $0) }
        runButton.target = self
        runButton.action = #selector(run)

        let data = makeDataView()
        let form = SettingsLayout.form([
            ("Name", nameField), ("Shortcut", recorder), ("Action", actionField), ("Entity", entityField),
            ("Data (JSON)", data), ("", suggestionNote), ("", runButton), ("", statusNote),
        ])
        form.cell(for: data)?.row?.yPlacement = .top
        dataView.setAccessibilityLabel("Data (JSON)")
        for field in textFields {
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        }
        view = form
        suggestionNote.show(nil)
        show(nil, problem: nil, status: nil)
    }

    private func makeDataView() -> NSView {
        dataView.delegate = self
        dataView.isRichText = false
        dataView.allowsUndo = true
        dataView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        // Typographic quotes and dashes would break the JSON.
        dataView.isAutomaticQuoteSubstitutionEnabled = false
        dataView.isAutomaticDashSubstitutionEnabled = false
        dataView.isAutomaticTextReplacementEnabled = false
        dataView.isAutomaticSpellingCorrectionEnabled = false
        dataView.autoresizingMask = .width
        dataView.textContainerInset = NSSize(width: 2, height: 4)

        let scrollView = NSScrollView()
        scrollView.documentView = dataView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.heightAnchor.constraint(equalToConstant: 84).isActive = true
        return scrollView
    }

    // MARK: Showing

    /// Leaves alone what is being typed. Call `discardInput` first to show another shortcut.
    /// - Parameter status: what happened when the shortcut last ran.
    func show(_ shortcut: Shortcut?, problem: ShortcutProblem?, status: String?) {
        self.shortcut = shortcut
        original = shortcut
        self.problem = problem
        self.status = status

        let shown = shortcut ?? Shortcut()
        if !nameField.isBeingEdited { nameField.stringValue = shown.name }
        if !actionField.isBeingEdited { actionField.stringValue = shown.action }
        if !entityField.isBeingEdited { entityField.stringValue = shown.entityIDs.joined(separator: ", ") }
        if !isEditingData, dataError == nil { replaceDataText(with: shown.data) }
        recorder.keys = shown.keys

        for control in textFields + [recorder] { control.isEnabled = shortcut != nil }
        dataView.isEditable = shortcut != nil
        offerEntities()
        showStatus()
    }

    private func showStatus() {
        runButton.isEnabled = dataError == nil && shortcut.flatMap { try? ServiceCall($0) } != nil
        if let message = dataError ?? problem?.message {
            statusNote.show(message, tone: .warning)
        } else {
            statusNote.show(status)
        }
    }

    var input: Input {
        Input(shortcut: shortcut.map(withTypedText), data: try? JSONValue.parseObject(dataView.string))
    }

    /// nil if the form says the same as when it was last shown.
    var unsavedInput: Input? {
        let input = input
        return input == Input(shortcut: original, data: original?.data ?? [:]) ? nil : input
    }

    /// Goes back to the last completed edit.
    func discardInput() {
        recorder.stop()
        for field in textFields { field.abortEditing() }
        replaceDataText(with: shortcut?.data ?? [:])
        // Another shortcut may follow, possibly with the same text.
        dataUndoManager.removeAllActions()
        dataError = nil
        if isEditingData { dataView.window?.makeFirstResponder(nil) }
        showStatus()
    }

    /// Forgets the undo steps of the old text. Applied to the new one, they would raise an exception or mix
    /// the data of two shortcuts.
    private func replaceDataText(with data: [String: JSONValue]) {
        let text = JSONValue.format(data)
        guard text != dataView.string else { return }
        dataView.string = text
        dataUndoManager.removeAllActions()
    }

    func offer(_ catalog: Catalog) {
        self.catalog = catalog
        actionField.removeAllItems()
        actionField.addItems(withObjectValues: catalog.actions)
        offerEntities()
    }

    private func offerEntities() {
        let entities = catalog.entities(for: actionField.stringValue)
        guard entityField.objectValues as? [String] != entities else { return }
        entityField.removeAllItems()
        entityField.addItems(withObjectValues: entities)
    }

    /// The cursor is in one of the fields.
    var isEditing: Bool {
        isEditingData || textFields.contains(where: \.isBeingEdited)
    }

    private var isEditingData: Bool {
        dataView.window?.firstResponder === dataView
    }

    // MARK: Editing

    @objc private func saveFields() {
        if let shortcut { report(withTypedText(shortcut)) }
    }

    private func withTypedText(_ shortcut: Shortcut) -> Shortcut {
        shortcut
            .setting(\.name, to: nameField.stringValue)
            .setting(\.action, to: actionField.stringValue.trimmingCharacters(in: .whitespaces))
            .setting(\.entityIDs, to: Shortcut.parseEntityIDs(entityField.stringValue))
    }

    private func save<Value>(_ keyPath: WritableKeyPath<Shortcut, Value>, _ value: Value) {
        guard let shortcut else { return }
        report(shortcut.setting(keyPath, to: value))
    }

    private func report(_ changed: Shortcut) {
        guard changed != shortcut else { return }
        shortcut = changed
        onChange(changed)
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        dataUndoManager
    }

    func textDidEndEditing(_ notification: Notification) {
        do {
            let data = try JSONValue.parseObject(dataView.string)
            dataError = nil
            showStatus()
            save(\.data, data)
        } catch {
            dataError = error.localizedDescription
            showStatus()
        }
    }

    /// Tab moves on to the next field, as in the rest of the form.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertTab): textView.window?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab): textView.window?.selectPreviousKeyView(nil)
        default: return false
        }
        return true
    }

    @objc private func run() {
        view.window?.makeFirstResponder(nil)
        if dataError == nil, let shortcut { onRun(shortcut) }
    }
}
