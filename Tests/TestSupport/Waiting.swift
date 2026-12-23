import Foundation

private let mostLooks = 500

/// Waits until a condition holds. Returns false if it still does not after 500 looks, which take five seconds or more.
///
/// All UI tests share the main thread. On a slow machine, a limit in seconds would pass while other tests have their
/// turn and the code under test has none.
@MainActor
public func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 1...mostLooks {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
