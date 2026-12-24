import Foundation

/// Lets requests through to one loopback address and refuses all others.
///
/// Debug builds and tests always use it. A mistake during development therefore cannot switch
/// anything in a real home.
struct GuardedTransport: HTTPTransport {
    private let allowedOrigin: String?
    private let wrapped: any HTTPTransport

    /// - Parameter allowedOrigin: address of the mock server. Ignored if it is not on this Mac, or if it uses
    ///   Home Assistant's own port, where the real one or a tunnel to it may be listening.
    init(allowedOrigin: String?, wrapping wrapped: any HTTPTransport) {
        let address = allowedOrigin.flatMap { try? ServerAddress(parsing: $0) }
        self.allowedOrigin = address.flatMap { $0.isLoopback && !$0.isStandardPort ? $0.origin : nil }
        self.wrapped = wrapped
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let destination = try ServerAddress(parsing: request.url?.absoluteString ?? "").origin
        guard destination == allowedOrigin else {
            throw HomeAssistantError.blockedInDevelopment(destination)
        }
        return try await wrapped.send(request)
    }
}

/// Chooses the transport for this build.
public enum DefaultTransport {
    /// Names the mock server, for example `http://127.0.0.1:5050`. When set, even a release build talks to
    /// nothing else, so the finished app can be tried out safely.
    public static let mockServerVariable = "HA_ASSISTANT_MOCK_SERVER"

    public static func make(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> any HTTPTransport {
        guard isGuarded(environment: environment, isDebugBuild: isDebugBuild) else { return URLSessionTransport() }
        return GuardedTransport(allowedOrigin: environment[mockServerVariable], wrapping: URLSessionTransport())
    }

    static func isGuarded(environment: [String: String], isDebugBuild: Bool) -> Bool {
        isDebugBuild || environment[mockServerVariable] != nil
    }

    private static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }
}
