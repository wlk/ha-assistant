import Testing

@testable import HAAssistantCore

@Suite("Launch at login")
struct LoginItemTests {
    @Test(
        "acts only when the config file and the system disagree",
        arguments: [
            (true, LoginItemStatus.disabled, LoginItemChange.register),
            (true, .enabled, nil),
            (true, .needsApproval, nil),
            (true, .unavailable, .register),
            (false, .enabled, .unregister),
            (false, .needsApproval, .unregister),
            (false, .disabled, nil),
            (false, .unavailable, nil),
        ] as [(Bool, LoginItemStatus, LoginItemChange?)])
    func decidesChange(wanted: Bool, status: LoginItemStatus, expected: LoginItemChange?) {
        #expect(LoginItemChange(wanted: wanted, status: status) == expected)
    }
}
