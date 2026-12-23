import AppKit
import HAAssistantCore

/// The list of shortcuts next to a form for the selected one.
final class ShortcutsPane: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Column: String, CaseIterable {
        case enabled, name, keys

        var width: CGFloat {
            switch self {
            case .enabled: 20
            case .name: 130
            case .keys: 72
            }
        }
    }

    let table = NSTableView()
    let editor = ShortcutEditor()
    let addRemoveControl = NSSegmentedControl()
    let configNote = SettingsLayout.note()

    private let model: AppModel
    private let confirmDiscard: (Shortcut) -> Bool
    /// The shortcut in the form. Edits go to it and to no other, wherever it is in the file by then.
    private var shown: ShortcutReference?
    /// Includes edits that could not be saved yet, so that further ones build on them.
    private var config: AppConfig { model.editedConfig }
    /// Set while the pane itself changes the table, which then reports selections nobody made.
    private var isUpdatingTable = false
    private var loading: Task<Void, Never>?

    /// - Parameter confirmDiscard: asks whether data that is not JSON may be thrown away.
    init(model: AppModel, confirmDiscard: @escaping (Shortcut) -> Bool) {
        self.model = model
        self.confirmDiscard = confirmDiscard
        super.init(nibName: nil, bundle: nil)
        title = "Shortcuts"
        model.observe(self) { [weak self] in self?.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override func loadView() {
        addChild(editor)
        editor.onChange = { [weak self] changed in
            guard let self, let shown = self.shown else { return }
            self.replace(shown, with: changed)
        }
        editor.onRun = { [model] in model.run($0) }
        editor.recorder.onRecording = { [model] isRecording in
            if isRecording { model.pause(for: .recording) } else { model.resume(from: .recording) }
        }

        let columns = NSStackView(views: [makeList(), editor.view])
        columns.alignment = .top
        columns.spacing = SettingsLayout.margin
        let content = NSStackView(views: [configNote, columns])
        content.orientation = .vertical
        content.alignment = .leading
        view = SettingsLayout.pane(containing: content)

        refresh()
        show(0)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        loadSuggestions()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        loading?.cancel()
    }

    private func makeList() -> NSView {
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: .init(column.rawValue))
            tableColumn.width = column.width
            tableColumn.resizingMask = column == .name ? .autoresizingMask : []
            table.addTableColumn(tableColumn)
        }
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Shortcuts")

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder

        addRemoveControl.segmentCount = 2
        addRemoveControl.trackingMode = .momentary
        addRemoveControl.target = self
        addRemoveControl.action = #selector(addOrRemove)
        for (segment, symbol, label) in [(0, "plus", "Add"), (1, "minus", "Remove")] {
            addRemoveControl.setImage(
                NSImage(systemSymbolName: symbol, accessibilityDescription: label), forSegment: segment)
            addRemoveControl.setToolTip("\(label) shortcut", forSegment: segment)
        }

        let list = NSStackView(views: [scrollView, addRemoveControl])
        list.orientation = .vertical
        list.alignment = .leading
        NSLayoutConstraint.activate([
            scrollView.widthAnchor.constraint(equalToConstant: 260),
            scrollView.heightAnchor.constraint(equalToConstant: 300),
        ])
        return list
    }

    // MARK: Showing

    /// Follows the shown shortcut to where it is now. The file can be edited at any time, also while
    /// something is being typed here.
    private func refresh() {
        guard isViewLoaded else { return }
        configNote.show(SettingsLayout.configMessage(model.configError), tone: .warning)
        // Keep what was typed if it could not be saved.
        guard model.configError == nil else { return }

        updateTable { table.reloadData() }
        if let index = shown.flatMap(config.index) { return show(index, keepingInput: true) }

        let input = editor.unsavedInput
        show(min(shown?.index ?? -1, config.shortcuts.count - 1))
        if let input, input != editor.input { showLostEdit() }
    }

    private func showLostEdit() {
        editor.statusNote.show(SettingsLayout.lostEditMessage, tone: .warning)
    }

    /// Selects a shortcut and fills in the form. Shows an empty form if there is none at this position.
    /// - Parameter keepingInput: whether it is still the same shortcut, so that what is being typed may stay.
    private func show(_ index: Int, keepingInput: Bool = false) {
        if !keepingInput { editor.discardInput() }
        shown = config.reference(at: index)
        updateTable { table.selectRowIndexes(shown == nil ? [] : [index], byExtendingSelection: false) }
        addRemoveControl.setEnabled(shown != nil, forSegment: 1)
        editor.show(
            shown?.shortcut, problem: model.problems[index], status: shown.flatMap { status(of: $0.shortcut) })
    }

    private func updateTable(_ change: () -> Void) {
        isUpdatingTable = true
        change()
        isUpdatingTable = false
    }

    private func status(of shortcut: Shortcut) -> String? {
        guard let outcome = model.lastOutcome, outcome.shortcut == shortcut else { return nil }
        return outcome.error?.localizedDescription ?? "Done."
    }

    func select(_ index: Int) {
        guard finishEditing() else { return }
        show(index)
        table.scrollRowToVisible(index)
    }

    private func loadSuggestions() {
        guard !model.config.server.token.isEmpty else {
            return editor.suggestionNote.show("Connect to Home Assistant under General to get suggestions here.")
        }
        loading?.cancel()
        loading = Task { [weak self, model] in
            do throws(HomeAssistantError) {
                let catalog = try await model.loadCatalog()
                self?.editor.offer(catalog)
                self?.editor.suggestionNote.show(nil)
            } catch {
                guard !Task.isCancelled else { return }
                self?.editor.suggestionNote.show("No suggestions. \(error.localizedDescription)")
            }
        }
    }

    // MARK: Editing

    // A failed save shows up in `configNote`, because the model reports it to its observers.

    /// Saves what is being typed. Asks first if it cannot be saved.
    /// - Returns: false if the user wants to go on editing.
    @discardableResult
    func finishEditing() -> Bool {
        if editor.isEditing { view.window?.makeFirstResponder(nil) }
        guard editor.dataError != nil, let shortcut = editor.shortcut else { return true }
        guard confirmDiscard(shortcut) else {
            view.window?.makeFirstResponder(editor.dataView)
            return false
        }
        editor.discardInput()
        return true
    }

    private func replace(_ reference: ShortcutReference, with shortcut: Shortcut) {
        if reference == shown { shown = ShortcutReference(index: reference.index, shortcut: shortcut) }
        edit(reference, retryLater: true) { $0.replacing(reference, with: shortcut) }
    }

    /// Changes one shortcut, or says so if the file has no such shortcut any more.
    private func edit(
        _ reference: ShortcutReference, retryLater: Bool = false, _ change: @escaping (AppConfig) -> AppConfig
    ) {
        var isMissing = false
        try? model.update(retryLater: retryLater) { config in
            isMissing = config.index(of: reference) == nil
            return change(config)
        }
        if isMissing { showLostEdit() }
    }

    @objc private func addOrRemove() {
        switch addRemoveControl.selectedSegment {
        case 0: add()
        case 1: removeSelected()
        default: break
        }
    }

    func add() {
        guard finishEditing(), (try? model.update { $0.addingShortcut() }) != nil else { return }
        select(config.shortcuts.count - 1)
        view.window?.makeFirstResponder(editor.nameField)
    }

    func removeSelected() {
        guard let shown else { return }
        // What is being typed goes away together with its shortcut.
        show(shown.index)
        edit(shown) { $0.removing(shown) }
    }

    @objc private func toggleEnabled(_ sender: NSButton) {
        guard let reference = config.reference(at: table.row(for: sender)) else { return }
        replace(reference, with: reference.shortcut.setting(\.isEnabled, to: sender.state == .on))
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        config.shortcuts.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard
            config.shortcuts.indices.contains(row),
            let column = (tableColumn?.identifier.rawValue).flatMap(Column.init)
        else { return nil }
        let shortcut = config.shortcuts[row]
        switch column {
        case .enabled:
            let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleEnabled))
            checkbox.state = shortcut.isEnabled ? .on : .off
            checkbox.setAccessibilityLabel("Enable \(shortcut.title)")
            return checkbox
        case .name:
            return cell(shortcut.title, warning: model.problems[row]?.message)
        case .keys:
            let cell = cell((try? KeyCombo(parsing: shortcut.keys).displayText) ?? shortcut.keys, warning: nil)
            cell.textField?.textColor = .secondaryLabelColor
            return cell
        }
    }

    private func cell(_ text: String, warning: String?) -> NSTableCellView {
        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: warning)
        icon.contentTintColor = .systemOrange
        icon.isHidden = warning == nil

        let content = NSStackView(views: [icon, label])
        content.spacing = 4
        content.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.textField = label
        cell.toolTip = warning
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// Asked before the user selects another row, or none.
    func selectionShouldChange(in tableView: NSTableView) -> Bool {
        finishEditing()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingTable else { return }
        // Usually nothing is open by now, but assistive software may select a row without asking first.
        // An open edit belongs to the shortcut in the form, and saving it may move the selected one.
        let selected = config.reference(at: table.selectedRow)
        guard finishEditing() else { return refresh() }
        show(selected.flatMap(config.index) ?? -1)
    }
}
