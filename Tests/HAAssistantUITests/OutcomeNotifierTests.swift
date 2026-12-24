import AppKit
import TestSupport
import Testing
import UserNotifications
import os

@testable import HAAssistantCore
@testable import HAAssistantUI

/// Stands in for macOS, so tests neither ask for permission nor show anything.
private final class FakeNotificationCenter: NotificationCenterConnecting {
    struct Refused: Error {}

    weak var delegate: (any UNUserNotificationCenterDelegate)?
    /// Answers the first, second, … question for permission.
    var answer: (Int) async throws -> Bool = { _ in true }
    private(set) var questions: [UNAuthorizationOptions] = []
    private(set) var posted: [UNNotificationRequest] = []

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        questions = questions + [options]
        return try await answer(questions.count)
    }

    func add(_ request: UNNotificationRequest) async throws {
        posted = posted + [request]
    }
}

@Suite("Notifications")
struct OutcomeNotifierTests {
    private let center = FakeNotificationCenter()

    private func outcome(_ error: HomeAssistantError?) -> AppModel.Outcome {
        AppModel.Outcome(shortcut: AppConfig.sample.shortcuts[0], error: error, date: .now)
    }

    @Test("says which shortcut failed and why, and leaves the sound to the app")
    func content() async throws {
        await OutcomeNotifier(center: center) {}.show(outcome(.unauthorized)).value
        let content = try #require(center.posted.first).content
        #expect(content.title == "Desk")
        #expect(content.body == HomeAssistantError.unauthorized.localizedDescription)
        #expect(content.sound == nil)
        #expect(center.questions == [.alert])
    }

    @Test("says which shortcut worked")
    func success() async throws {
        await OutcomeNotifier(center: center) {}.show(outcome(nil)).value
        let content = try #require(center.posted.first).content
        #expect(content.title == "Desk")
        #expect(content.body == "Done.")
        #expect(content.sound == nil)
    }

    @Test("a success never takes the place of a failure, not even while macOS is still thinking about permission")
    func keepsFailure() async {
        let notifier = OutcomeNotifier(center: center) {}
        let results = [notifier.show(outcome(.unauthorized)), notifier.show(outcome(nil))]
        for result in results { await result.value }
        #expect(
            Set(center.posted.map(\.content.body)) == [HomeAssistantError.unauthorized.localizedDescription, "Done."])
        #expect(Set(center.posted.map(\.identifier)).count == 2)
    }

    @Test("a new failure replaces the one before")
    func replaces() async {
        let notifier = OutcomeNotifier(center: center) {}
        await notifier.show(outcome(.unauthorized)).value
        await notifier.show(outcome(.notFound)).value
        #expect(center.posted.count == 2)
        #expect(Set(center.posted.map(\.identifier)).count == 1)
        #expect(center.posted.last?.content.body == HomeAssistantError.notFound.localizedDescription)
    }

    @Test("after a late yes to the permission prompt, only the latest failure is shown")
    func lateAnswer() async {
        let notifier = OutcomeNotifier(center: center) {}
        let failures = [notifier.show(outcome(.unauthorized)), notifier.show(outcome(.notFound))]
        for failure in failures { await failure.value }
        #expect(center.questions.count == 2)
        #expect(center.posted.map(\.content.body) == [HomeAssistantError.notFound.localizedDescription])
    }

    @Test("trying again while the permission prompt is open does not lose the failure")
    func openPrompt() async {
        let (prompt, user) = AsyncStream<Bool>.makeStream()
        center.answer = { question in
            // Only the first question waits for the user.
            if question == 1 { for await isAllowed in prompt { return isAllowed } }
            return false
        }
        let notifier = OutcomeNotifier(center: center) {}
        let first = notifier.show(outcome(.unauthorized))
        await notifier.show(outcome(.notFound)).value
        #expect(center.posted.isEmpty)
        user.yield(true)
        await first.value
        #expect(center.posted.map(\.content.body) == [HomeAssistantError.notFound.localizedDescription])
    }

    @Test("keeps passwords in addresses to itself, because others may see a locked screen")
    func discreet() async {
        let address = HomeAssistantError.invalidAddress("https://me:hunter2@ha.test")
        await OutcomeNotifier(center: center) {}.show(outcome(address)).value
        #expect(center.posted.map(\.content.body) == [address.discreetDescription])
    }

    @Test(
        "shows nothing without permission",
        arguments: [.success(false), .failure(FakeNotificationCenter.Refused())] as [Result<Bool, any Error>])
    func withoutPermission(answer: Result<Bool, any Error>) async {
        center.answer = { _ in try answer.get() }
        await OutcomeNotifier(center: center) {}.show(outcome(.unauthorized)).value
        #expect(center.questions.count == 1)
        #expect(center.posted.isEmpty)
    }

    @Test("a click leads to the settings, and nothing is held back while the app is in front")
    func delegate() async throws {
        let clicks = Counter()
        let notifier = OutcomeNotifier(center: center) { clicks.value += 1 }
        #expect(center.delegate === notifier)
        // Only macOS creates these. Empty ones will do, because nothing looks into them.
        func empty<Object: NSObject>(_ type: Object.Type) throws -> Object {
            try #require(class_createInstance(type, 0) as? Object)
        }
        let system = try empty(UNUserNotificationCenter.self)
        // Called the way macOS does it. A method with a slightly different signature would not be found.
        let delegate = try #require(center.delegate)
        let isAnswered = OSAllocatedUnfairLock(initialState: false)
        delegate.userNotificationCenter?(system, didReceive: try empty(UNNotificationResponse.self)) {
            isAnswered.withLock { $0 = true }
        }
        #expect(isAnswered.withLock { $0 })
        #expect(await eventually { clicks.value == 1 })

        let options = OSAllocatedUnfairLock<UNNotificationPresentationOptions>(initialState: [])
        delegate.userNotificationCenter?(system, willPresent: try empty(UNNotification.self)) { chosen in
            options.withLock { $0 = chosen }
        }
        #expect(options.withLock { $0 } == [.banner, .list])
    }

    // MARK: The whole app

    /// Runs the app with a server that answers with `status`, and presses the keys of the second shortcut.
    private func press(_ config: AppConfig, status: Int) async throws -> FakeSounds {
        _ = NSApplication.shared
        let fixture = try ModelFixture(config, transport: StubTransport(status: status))
        let sounds = FakeSounds()
        let app = AppDelegate(model: fixture.model, sounds: sounds)
        app.launch(notifications: center)
        #expect(center.questions.isEmpty)

        try fixture.hotKeys.press("ctrl+opt+m")
        #expect(await eventually { !sounds.played.isEmpty })
        // By now the notifier was called, if at all. This gives it its turn to ask for permission.
        await Task {}.value
        withExtendedLifetime(app) {}
        return sounds
    }

    @Test("a failing key press sounds and shows the reason. Nobody is asked for permission before")
    func failingKeyPress() async throws {
        let sounds = try await press(.sample, status: 401)
        #expect(sounds.played == [.alert])
        #expect(await eventually { center.posted.map(\.content.title) == ["Movie"] })
    }

    @Test("a key press that works is neither heard nor seen, and nobody is asked for permission")
    func workingKeyPress() async throws {
        let sounds = try await press(.sample, status: 200)
        #expect(sounds.played == [.silent])
        #expect(center.questions.isEmpty)
    }

    @Test("a key press follows the settings for its result", arguments: [200, 401])
    func configuredKeyPress(status: Int) async throws {
        let config = AppConfig.sample.setting(
            \.notifications,
            to: NotificationsConfig(
                failure: NotificationStyle(showsPopup: false, sound: .named("Glass")),
                success: NotificationStyle(showsPopup: true, sound: .named("Hero"))))
        let sounds = try await press(config, status: status)
        #expect(sounds.played == [.named(status == 200 ? "Hero" : "Glass")])
        if status == 200 {
            #expect(await eventually { center.posted.map(\.content.body) == ["Done."] })
        } else {
            #expect(center.questions.isEmpty)
        }
    }
}
