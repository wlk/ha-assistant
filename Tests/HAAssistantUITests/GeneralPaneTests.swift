import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: General")
struct GeneralPaneTests {
    @Test("shows the login item choice. A click saves it and tells macOS")
    func savesLoginItem() throws {
        let fixture = try ModelFixture(AppConfig(launchAtLogin: true))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        #expect(pane.loginCheckbox.state == .on)
        for isOn in [false, true] {
            pane.loginCheckbox.performClick(nil)
            #expect(fixture.saved?.launchAtLogin == isOn)
            #expect(fixture.loginItem.status == (isOn ? .enabled : .disabled))
        }
    }

    @Test(
        "reports the result of a connection test",
        arguments: [
            (200, #"{"location_name":"Home","version":"2026.12.1"}"#, "Connected to Home, Home Assistant 2026.12.1."),
            (401, "", "Home Assistant did not accept the access token. Create a new one and paste it in Settings."),
        ])
    func testsConnection(status: Int, body: String, expected: String) async throws {
        let fixture = try ModelFixture(.sample, transport: StubTransport(status: status, body: body))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.testConnection()
        #expect(await eventually { pane.connectionNote.stringValue == expected })
        #expect(fixture.transport.requests.map(\.httpMethod) == ["GET"])
    }

    @Test("opens the token page of this server")
    func opensTokenPage() throws {
        var opened: [URL] = []
        let pane = GeneralPane(model: try ModelFixture(.sample).model) { opened.append($0) }
        pane.loadViewIfNeeded()
        pane.createToken()
        #expect(opened.map(\.absoluteString) == ["http://ha.test:8123/profile/security"])
    }

    @Test("a connection test first saves what is being typed")
    func testSavesInput() async throws {
        let fixture = try ModelFixture(.sample)
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        startTyping("http://typed.test", into: pane.addressField, in: window)
        pane.testConnection()
        #expect(pane.connectionNote.stringValue == "Connecting…")
        #expect(await eventually { fixture.transport.requests.first?.url?.host() == "typed.test" })
    }

    @Test(
        "comments on the address",
        arguments: [("http://ha.test", "Not encrypted"), ("https://ha.test", ""), ("ha.test", "starts with http")])
    func addressNote(address: String, expected: String) throws {
        let pane = GeneralPane(model: try ModelFixture(AppConfig.sample.setting(\.server.url, to: address)).model)
        pane.loadViewIfNeeded()
        #expect(pane.addressNote.isHidden == expected.isEmpty)
        #expect(expected.isEmpty || pane.addressNote.stringValue.contains(expected))
    }

    @Test("says when macOS holds the login item back")
    func loginItemNote() throws {
        let fixture = try ModelFixture(AppConfig.sample.setting(\.launchAtLogin, to: true))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        #expect(pane.loginNote.isHidden)
        fixture.loginItem.status = .needsApproval
        try fixture.model.update { $0.setting(\.server.token, to: "other") }
        #expect(pane.loginNote.stringValue.contains("Login Items"))
    }

    // MARK: The file changes while the window is open

    @Test("shows what the file says, keeps typed text while it is broken, and follows the repaired one")
    func brokenFile() throws {
        let fixture = try ModelFixture(.sample)
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        #expect(pane.addressField.stringValue == "http://ha.test:8123")
        #expect(pane.tokenField.stringValue == "secret")

        try fixture.breakFile()
        type("http://typed.test", into: pane.addressField, in: window)
        #expect(pane.addressField.stringValue == "http://typed.test")
        #expect(pane.configNote.stringValue.contains("not valid"))
        #expect(try String(contentsOf: fixture.model.configFileURL, encoding: .utf8) == "{ oops")

        try Data(#"{"server":{"url":"http://edited.test"}}"#.utf8).write(to: fixture.model.configFileURL)
        fixture.model.reload()
        #expect(pane.addressField.stringValue == "http://edited.test")
        #expect(pane.configNote.stringValue.contains("was not saved"))
        type("http://again.test", into: pane.addressField, in: window)
        #expect(pane.configNote.isHidden)
        type("first-token", into: pane.tokenField, in: window)
        #expect(fixture.saved?.server == ServerConfig(url: "http://again.test", token: "first-token"))
        #expect(pane.configNote.isHidden)
    }

    @Test("opened while the file is broken, it shows the last good settings, and visiting the fields changes nothing")
    func openedWhileBroken() throws {
        let fixture = try ModelFixture(AppConfig.sample.setting(\.launchAtLogin, to: true))
        try fixture.breakFile()
        fixture.model.reload()
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        #expect(pane.addressField.stringValue == "http://ha.test:8123")
        #expect(pane.tokenField.stringValue == "secret")
        #expect(pane.loginCheckbox.state == .on)
        for field in [pane.addressField, pane.tokenField, nil] { window.makeFirstResponder(field) }
        #expect(!fixture.model.hasUnsavedEdits)
    }

    /// The app may notice the edit before or after the cursor leaves the field.
    @Test("a field that has the focus but was not touched never writes its old text back", arguments: [true, false])
    func untouchedField(noticedFirst: Bool) throws {
        let fixture = try ModelFixture(.sample)
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        let moved = ServerConfig(url: "https://new.test", token: "new-token")

        for field in [pane.addressField, pane.tokenField] {
            window.makeFirstResponder(field)
            try fixture.editFile { $0.setting(\.server, to: moved) }
            if noticedFirst { fixture.model.reload() }
            window.makeFirstResponder(nil)
            fixture.model.reload()
            #expect(fixture.saved?.server == moved)
            #expect(pane.addressField.stringValue == moved.url)
            #expect(pane.tokenField.stringValue == moved.token)
            try fixture.model.update { _ in .sample }
        }
    }

    @Test(
        "typed text survives an edit elsewhere in the file and changes only its own setting", arguments: [true, false])
    func typedTextSurvives(noticedFirst: Bool) throws {
        let fixture = try ModelFixture()
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        startTyping("http://typed.test", into: pane.addressField, in: window)
        try fixture.editFile { $0.setting(\.server.token, to: "new-token") }
        if noticedFirst { fixture.model.reload() }
        #expect(pane.addressField.stringValue == "http://typed.test")
        window.makeFirstResponder(nil)
        #expect(fixture.saved?.server == ServerConfig(url: "http://typed.test", token: "new-token"))
    }
}
