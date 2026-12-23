import AppKit
import HAAssistantCore

/// The icon in the menu bar and its menu.
final class StatusItemController: NSObject, NSMenuDelegate {
    private static let confirmationTime: Duration = .seconds(1)

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    private let model: AppModel
    private let openSettings: () -> Void
    private let onFailure: (HomeAssistantError, Shortcut) -> Void
    private var indicator: OutcomeIndicator
    private var revert: Task<Void, Never>?

    /// - Parameter onFailure: called once for every action that failed or got no answer.
    init(
        model: AppModel, openSettings: @escaping () -> Void,
        onFailure: @escaping (HomeAssistantError, Shortcut) -> Void
    ) {
        self.model = model
        self.openSettings = openSettings
        self.onFailure = onFailure
        self.indicator = OutcomeIndicator(lastSeen: model.lastOutcome)
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        model.observe(self) { [weak self] in self?.refresh() }
        refresh()
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items = MenuContent(model: model, openSettings: openSettings).items()
    }

    /// While the menu is open it reacts to the same keys itself. Without the pause, macOS would hold the
    /// hot key back and run the action a second time after the menu closes.
    ///
    /// The menu tells how the last action went, so that counts as seen. A result that arrives while the menu
    /// is open does not, because the menu no longer changes.
    func menuWillOpen(_ menu: NSMenu) {
        model.pause(for: .menu)
        indicator = indicator.acknowledged()
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        model.resume(from: .menu)
    }

    // MARK: Icon

    private func refresh() {
        let updated = indicator.updated(with: model.lastOutcome)
        if updated != indicator, let outcome = model.lastOutcome, let error = outcome.error {
            onFailure(error, outcome.shortcut)
        }
        indicator = updated

        let icon = model.configError == nil ? indicator.icon : .attention
        statusItem.button?.image = icon.image
        statusItem.button?.toolTip = MenuContent(model: model, openSettings: openSettings).message ?? "HA assistant"

        revert?.cancel()
        guard icon == .done else { return }
        revert = Task { [weak self] in
            try? await Task.sleep(for: Self.confirmationTime)
            guard !Task.isCancelled, let self else { return }
            self.indicator = self.indicator.acknowledged()
            self.refresh()
        }
    }
}

/// Decides which icon to show. Success is confirmed briefly, a failure stays until it has been seen.
struct OutcomeIndicator: Equatable {
    private(set) var icon: MenuBarIcon = .idle
    private let lastSeen: AppModel.Outcome?

    init(lastSeen: AppModel.Outcome?, icon: MenuBarIcon = .idle) {
        self.lastSeen = lastSeen
        self.icon = icon
    }

    func updated(with outcome: AppModel.Outcome?) -> OutcomeIndicator {
        guard let outcome, outcome != lastSeen else { return self }
        let icon: MenuBarIcon =
            switch outcome.error {
            case nil: .done
            case .noAnswer?: .unsure
            case .some: .attention
            }
        return OutcomeIndicator(lastSeen: outcome, icon: icon)
    }

    func acknowledged() -> OutcomeIndicator {
        OutcomeIndicator(lastSeen: lastSeen, icon: .idle)
    }
}
