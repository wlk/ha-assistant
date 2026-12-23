import AppKit
import HAAssistantCore
import TestSupport
import Testing
import UserNotifications
import os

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

@Suite("Failure notifications")
struct FailureNotifierTests {
    private let center = FakeNotificationCenter()
    private let desk = AppConfig.sample.shortcuts[0]

    @Test("says which shortcut failed and why, and leaves the sound to the app")
    func content() async throws {
        await FailureNotifier(center: center) {}.show(.unauthorized, of: desk).value
        let content = try #require(center.posted.first).content
        #expect(content.title == "Desk")
        #expect(content.body == HomeAssistantError.unauthorized.localizedDescription)
        #expect(content.sound == nil)
        #expect(center.questions == [.alert])
    }

    @Test("a new failure replaces the one before")
    func replaces() async {
        let notifier = FailureNotifier(center: center) {}
        await notifier.show(.unauthorized, of: desk).value
        await notifier.show(.notFound, of: desk).value
        #expect(center.posted.count == 2)
        #expect(Set(center.posted.map(\.identifier)).count == 1)
        #expect(center.posted.last?.content.body == HomeAssistantError.notFound.localizedDescription)
    }

    @Test("after a late yes to the permission prompt, only the latest failure is shown")
    func lateAnswer() async {
        let notifier = FailureNotifier(center: center) {}
        let failures = [notifier.show(.unauthorized, of: desk), notifier.show(.notFound, of: desk)]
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
        let notifier = FailureNotifier(center: center) {}
        let first = notifier.show(.unauthorized, of: desk)
        await notifier.show(.notFound, of: desk).value
        #expect(center.posted.isEmpty)
        user.yield(true)
        await first.value
        #expect(center.posted.map(\.content.body) == [HomeAssistantError.notFound.localizedDescription])
    }

    @Test("keeps passwords in addresses to itself, because others may see a locked screen")
    func discreet() async {
        let address = HomeAssistantError.invalidAddress("https://me:hunter2@ha.test")
        await FailureNotifier(center: center) {}.show(address, of: desk).value
        #expect(center.posted.map(\.content.body) == [address.discreetDescription])
    }

    @Test(
        "shows nothing without permission",
        arguments: [.success(false), .failure(FakeNotificationCenter.Refused())] as [Result<Bool, any Error>])
    func withoutPermission(answer: Result<Bool, any Error>) async {
        center.answer = { _ in try answer.get() }
        await FailureNotifier(center: center) {}.show(.unauthorized, of: desk).value
        #expect(center.questions.count == 1)
        #expect(center.posted.isEmpty)
    }

    @Test("a click leads to the settings, and nothing is held back while the app is in front")
    func delegate() async throws {
        let clicks = Counter()
        let notifier = FailureNotifier(center: center) { clicks.value += 1 }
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

    @Test("a failing key press sounds and shows the reason. Nobody is asked for permission before")
    func wholeApp() async throws {
        _ = NSApplication.shared
        let fixture = try ModelFixture(.sample, transport: StubTransport(status: 401))
        let sounds = Counter()
        let app = AppDelegate(model: fixture.model)
        app.launch(notifications: center, alert: { sounds.value += 1 })
        #expect(center.questions.isEmpty)

        try fixture.hotKeys.press("ctrl+opt+m")
        #expect(await eventually { center.posted.map(\.content.title) == ["Movie"] })
        #expect(sounds.value == 1)
        withExtendedLifetime(app) {}
    }
}
