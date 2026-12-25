import AppKit
import MockHomeAssistant
import TestSupport
import Testing

@testable import HAAssistantCore
@testable import HAAssistantUI

/// The complete app, from the config file to the server. Only the physical key press is simulated.
@MainActor
@Suite("End to end")
struct EndToEndTests {
    private func write(_ shortcuts: String, server: String, to file: URL) throws {
        let json = #"{"server":{"url":"\#(server)","token":"mock-token"},"shortcuts":[\#(shortcuts)]}"#
        try Data(json.utf8).write(to: file)
    }

    private func press(id: UInt32) -> Bool {
        pressHotKey(id: id, signature: CarbonHotKeys.signature) == noErr
    }

    @Test("a hot key runs the action from the config file, and edits to the file take effect")
    func hotKeyReachesServer() async throws {
        let server = try MockHomeAssistantServer()
        let origin = try await server.start()
        defer { server.stop() }
        let folder = try TemporaryDirectory()
        let file = folder.file("config.json")
        let desk = #"{"keys":"ctrl+opt+shift+cmd+f16","action":"light.toggle","entity_id":"light.desk"}"#
        let scene = #"{"keys":"ctrl+opt+shift+cmd+f15","action":"scene.turn_on","entity_id":"scene.movie"}"#
        try write(desk, server: origin, to: file)

        _ = NSApplication.shared
        let app = AppDelegate(
            model: AppModel(
                store: ConfigStore(fileURL: file), hotKeys: CarbonHotKeys(), loginItem: FakeLoginItem(),
                transport: DefaultTransport.make(environment: [DefaultTransport.mockServerVariable: origin])))
        app.launch(notifications: nil)

        #expect(press(id: 1))
        #expect(await eventually { server.calls.map(\.action) == ["light.toggle"] })

        // Hot keys are numbered in the order they are registered, and numbers are never reused.
        try write("\(desk),\(scene)", server: origin, to: file)
        #expect(await eventually { press(id: 3) })
        #expect(await eventually { server.calls.map(\.action) == ["light.toggle", "scene.turn_on"] })
        #expect(server.calls.last?.body == #"{"entity_id":"scene.movie"}"#)
    }
}
