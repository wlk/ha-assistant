import AppKit
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

@Suite("Settings: General")
struct GeneralPaneTests {
    private final class Browser {
        var opened: [URL] = []
    }

    @Test("shows the configuration")
    func showsConfiguration() throws {
        let fixture = try ModelFixture(AppConfig.sample.setting(\.launchAtLogin, to: true))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        #expect(pane.addressField.stringValue == "http://ha.test:8123")
        #expect(pane.tokenField.stringValue == "secret")
        #expect(pane.loginCheckbox.state == .on)
    }

    @Test("saves a field when it is left")
    func savesFields() throws {
        let fixture = try ModelFixture()
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        type("https://ha.example.com", into: pane.addressField, in: window)
        type("new-token", into: pane.tokenField, in: window)
        #expect(fixture.saved?.server.url == "https://ha.example.com")
        #expect(fixture.saved?.server.token == "new-token")
    }

    @Test("saves the login item choice")
    func savesLoginItem() throws {
        let fixture = try ModelFixture()
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.loginCheckbox.performClick(nil)
        #expect(fixture.saved?.launchAtLogin == true)
        #expect(fixture.loginItem.status == .enabled)
    }

    @Test("reports the result of a connection test")
    func testsConnection() async throws {
        let fixture = try ModelFixture(
            .sample, transport: StubTransport(body: #"{"location_name":"Home","version":"2026.12.1"}"#))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.testConnection()
        #expect(await eventually { pane.connectionNote.stringValue == "Connected to Home, Home Assistant 2026.12.1." })
        #expect(fixture.transport.requests.map(\.httpMethod) == ["GET"])
    }

    @Test("explains a failed connection test")
    func explainsFailedTest() async throws {
        let fixture = try ModelFixture(.sample, transport: StubTransport(status: 401))
        let pane = GeneralPane(model: fixture.model)
        pane.loadViewIfNeeded()
        pane.testConnection()
        #expect(await eventually { pane.connectionNote.stringValue.contains("did not accept the access token") })
    }

    @Test("opens the token page of this server")
    func opensTokenPage() throws {
        let browser = Browser()
        let pane = GeneralPane(model: try ModelFixture(.sample).model) { browser.opened.append($0) }
        pane.loadViewIfNeeded()
        pane.createToken()
        #expect(browser.opened.map(\.absoluteString) == ["http://ha.test:8123/profile/security"])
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

    @Test("keeps typed text while the file is broken, and follows the repaired file")
    func brokenFile() throws {
        let fixture = try ModelFixture(.sample)
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)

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
        #expect(fixture.saved?.server.url == "http://again.test")
        #expect(pane.configNote.isHidden)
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

    @Test("typed text survives an edit elsewhere in the file and changes only its own setting")
    func typedTextSurvives() throws {
        let fixture = try ModelFixture(.sample)
        let pane = GeneralPane(model: fixture.model)
        let window = window(for: pane)
        startTyping("http://typed.test", into: pane.addressField, in: window)
        try fixture.editFile { $0.setting(\.server.token, to: "new-token") }
        fixture.model.reload()
        #expect(pane.addressField.stringValue == "http://typed.test")
        window.makeFirstResponder(nil)
        #expect(fixture.saved?.server.url == "http://typed.test")
        #expect(fixture.saved?.server.token == "new-token")
    }
}
