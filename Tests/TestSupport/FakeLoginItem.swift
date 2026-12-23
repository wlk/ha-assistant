import HAAssistantCore

/// Stands in for macOS login items, so tests never change the real ones.
@MainActor
public final class FakeLoginItem: LoginItemControlling {
    public struct Refused: Error {}

    public var status: LoginItemStatus
    public var refuses = false

    public init(status: LoginItemStatus = .disabled) {
        self.status = status
    }

    public func register() throws {
        guard !refuses else { throw Refused() }
        status = .enabled
    }

    public func unregister() throws {
        guard !refuses else { throw Refused() }
        status = .disabled
    }
}
