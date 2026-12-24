import AppKit
import HAAssistantCore

/// Building blocks shared by the settings panes.
enum SettingsLayout {
    static let margin: CGFloat = 20
    private static let paneWidth: CGFloat = 680
    static let lostEditMessage = "The config file was changed. Your last edit here was not saved."
    /// Strong enough to shrink the window to the form, too weak to squeeze the controls in it.
    private static let formHugging = NSLayoutConstraint.Priority(600)

    /// Rows with right-aligned labels in front of left-aligned controls, as in macOS settings.
    static func form(_ rows: [(label: String, content: NSView)]) -> NSGridView {
        let grid = NSGridView(
            views: rows.map { row in
                if !row.label.isEmpty { row.content.setAccessibilityLabel(row.label) }
                return [NSTextField(labelWithString: row.label.isEmpty ? "" : "\(row.label):"), row.content]
            })
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.rowAlignment = .none
        grid.yPlacement = .center
        grid.column(at: 0).xPlacement = .trailing
        grid.setContentHuggingPriority(formHugging, for: .vertical)
        return grid
    }

    /// Small explanatory text that wraps. Hidden while empty.
    static func note() -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.isHidden = true
        return label
    }

    /// Tells what is wrong with the config file. Until that is fixed, the settings cannot be saved either.
    static func configMessage(_ error: ConfigError?) -> String? {
        error.map { "\($0.localizedDescription) Changes made here are not saved." }
    }

    /// Sends `action` when the user confirms a field, leaves it or picks a suggestion.
    static func configure(_ field: NSTextField, target: AnyObject, action: Selector) {
        field.target = target
        field.action = action
        (field.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
    }

    /// A frame around a list or a text area, with a scroll bar if there is more to see.
    static func scrollView(for content: NSView, height: CGFloat) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.documentView = content
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.heightAnchor.constraint(equalToConstant: height).isActive = true
        return scrollView
    }

    /// Puts content into a pane with the usual margins.
    static func pane(containing content: NSView) -> NSView {
        let pane = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(content)
        NSLayoutConstraint.activate([
            pane.widthAnchor.constraint(equalToConstant: paneWidth),
            content.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -margin),
            content.topAnchor.constraint(equalTo: pane.topAnchor, constant: margin),
            content.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -margin),
        ])
        return pane
    }
}

extension NSTextField {
    enum Tone {
        case neutral
        case warning
    }

    /// Shows a message, or hides the label when there is none.
    func show(_ message: String?, tone: Tone = .neutral) {
        stringValue = message ?? ""
        isHidden = stringValue.isEmpty
        // An empty row of a form would leave a gap.
        (superview as? NSGridView)?.cell(for: self)?.row?.isHidden = isHidden
        textColor = tone == .warning ? .systemOrange : .secondaryLabelColor
    }

    var isBeingEdited: Bool {
        currentEditor() != nil
    }

    /// Shows a new value, unless the user is typing something else than `old`, which was shown before.
    /// - Returns: whether this overwrote text that was typed, but could not be saved.
    func update(from old: String, to new: String) -> Bool {
        guard !isBeingEdited || stringValue == old else { return false }
        let isOverwriting = stringValue != old && stringValue != new
        stringValue = new
        return isOverwriting
    }
}
