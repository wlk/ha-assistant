import AppKit
import HAAssistantCore
import Testing

@testable import HAAssistantUI

@Suite("App shell")
struct AppShellTests {
    @Test("the settings window has all panes and is let go when closed")
    func settingsWindow() throws {
        var closed = 0
        let controller = SettingsWindowController(model: try ModelFixture(.sample).model) { closed += 1 }
        let tabs = try #require(controller.window?.contentViewController as? NSTabViewController)
        #expect(tabs.tabViewItems.map(\.label) == ["General", "Shortcuts", "Notifications"])
        controller.window?.close()
        #expect(closed == 1)
    }

    @Test("the window stays open if the user wants to correct broken data")
    func closingAsks() throws {
        let fixture = try ModelFixture(.sample)
        var discard = false
        let pane = ShortcutsPane(model: fixture.model) { _ in discard }
        let controller = SettingsWindowController(model: fixture.model, shortcutsPane: pane) {}
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? NSTabViewController)
        tabs.selectedTabViewItemIndex = 1
        window.makeFirstResponder(pane.editor.dataView)
        pane.editor.dataView.string = "{broken"
        tabs.selectedTabViewItemIndex = 0

        #expect(!controller.windowShouldClose(window))
        #expect(tabs.selectedTabViewItemIndex == 1)
        #expect(pane.editor.dataView.string == "{broken")
        discard = true
        #expect(controller.windowShouldClose(window))
    }

    @Test("in the settings, text can be copied and pasted, and the window closed, with the usual keys")
    func mainMenu() throws {
        let app = NSApplication.shared
        _ = AppDelegate(model: try ModelFixture(.sample).model, sounds: FakeSounds()).makeSettings()
        let items = app.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? []
        let keys = Dictionary(
            items.filter { !$0.keyEquivalent.isEmpty }.map { ($0.keyEquivalent, $0) },
            uniquingKeysWith: { a, _ in a })
        #expect(keys[","]?.title == "Settings…")
        for (key, action) in [
            ("x", "cut:"), ("c", "copy:"), ("v", "paste:"), ("a", "selectAll:"), ("w", "performClose:"),
            ("m", "performMiniaturize:"), ("q", "terminate:"),
        ] {
            #expect(keys[key]?.action.map(NSStringFromSelector) == action, "⌘\(key)")
        }
    }

    @Test("controls keep their natural height, with labels centered beside them")
    func formLayout() throws {
        let controller = SettingsWindowController(model: try ModelFixture(.sample).model) {}
        let tabs = try #require(controller.window?.contentViewController as? NSTabViewController)
        let general = try #require(tabs.tabViewItems[0].viewController as? GeneralPane)
        let shortcuts = try #require(tabs.tabViewItems[1].viewController as? ShortcutsPane)
        for (tab, fields) in [
            [general.addressField, general.tokenField],
            [shortcuts.editor.nameField, shortcuts.editor.actionField, shortcuts.editor.entityField],
        ].enumerated() {
            tabs.selectedTabViewItemIndex = tab
            controller.window?.layoutIfNeeded()
            for field in fields {
                let row = try #require((field.superview as? NSGridView)?.cell(for: field)?.row)
                let label = try #require(row.cell(at: 0).contentView)
                #expect(field.frame.height >= field.intrinsicContentSize.height)
                #expect(abs(label.frame.midY - field.frame.midY) <= 1)
            }
        }
    }

    @Test("the config file can be chosen on the command line")
    func launchOptions() {
        let support = URL(fileURLWithPath: "/Support")
        func path(_ arguments: String...) -> String {
            LaunchOptions.configFile(arguments: arguments, applicationSupport: support).path
        }
        #expect(path("--config", "/tmp/a.json") == "/tmp/a.json")
        #expect(path("--config", "~/a.json") == NSHomeDirectory() + "/a.json")
        // Debug builds have a folder of their own.
        #expect(path() == "/Support/HA assistant (Debug)/config.json")
        #expect(path("--config") == "/Support/HA assistant (Debug)/config.json")
    }

    @Test("an executable without its bundle counts as the same app")
    func identifier() throws {
        let root = URL(filePath: #filePath).appending(path: "../../..").standardized
        let plist = try Data(contentsOf: root.appending(path: "Resources/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
        let installed = try #require(info?["CFBundleIdentifier"] as? String)
        // Debug builds are an app of their own. See scripts/bundle.sh.
        #expect(LaunchOptions.identifier(ofBundle: nil) == "\(installed).debug")
        #expect(LaunchOptions.identifier(ofBundle: installed) == installed)
    }

    @Test("only an installed copy may open at login")
    func loginItemLocation() {
        #expect(SystemLoginItem.isInstalled(URL(fileURLWithPath: "/Applications/HA assistant.app")))
        #expect(SystemLoginItem.isInstalled(URL(fileURLWithPath: NSHomeDirectory() + "/Applications/HA assistant.app")))
        #expect(!SystemLoginItem.isInstalled(URL(fileURLWithPath: "/Users/x/project/dist/HA assistant.app")))
        #expect(!SystemLoginItem.isInstalled(URL(fileURLWithPath: "/ApplicationsOld/HA assistant.app")))
    }
}
