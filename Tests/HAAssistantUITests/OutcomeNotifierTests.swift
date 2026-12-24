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

    /// Others may see a locked screen, and an address can contain a password.
    @Test(
        "says which shortcut it was and how it ended, but names no address, and leaves the sound to the app",
        arguments: [
            (.unauthorized, HomeAssistantError.unauthorized.localizedDescription),
            (.invalidAddress("https://me:hunter2@ha.test"), HomeAssistantError.invalidAddress("").discreetDescription),
            (nil, "Done."),
        ] as [(HomeAssistantError?, String)])
    func content(error: HomeAssistantError?, body: String) async throws {
        await OutcomeNotifier(center: center) {}.show(outcome(error)).value
        let content = try #require(center.posted.first).content
        #expect(content.title == "Desk")
        #expect(content.body == body)
        #expect(content.sound == nil)
        #expect(center.questions == [.alert])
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

    @Test("of several failures at once only the latest is shown, and a success beside it", arguments: [false, true])
    func severalAtOnce(isAnswerLate: Bool) async {
        // With an answer at once, each task is done before the next one starts. With a late one, all of them ask first.
        center.answer = { _ in
            if isAnswerLate { await Task.yield() }
            return true
        }
        let notifier = OutcomeNotifier(center: center) {}
        let results = [.unauthorized, .notFound, nil].map { notifier.show(outcome($0)) }
        for result in results { await result.value }
        #expect(center.questions.count == 3)
        #expect(center.posted.count == 2)
        #expect(Set(center.posted.map(\.content.body)) == [HomeAssistantError.notFound.localizedDescription, "Done."])
        #expect(Set(center.posted.map(\.identifier)).count == 2)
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
        #expect(await eventually { center.questions.count == 1 })
        await notifier.show(outcome(.notFound)).value
        #expect(center.posted.isEmpty)
        user.yield(true)
        await first.value
        #expect(center.posted.map(\.content.body) == [HomeAssistantError.notFound.localizedDescription])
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
        var clicks = 0
        let notifier = OutcomeNotifier(center: center) { clicks += 1 }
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
        #expect(await eventually { clicks == 1 })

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
        // A question asked at launch would only come with the next task.
        await Task {}.value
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
