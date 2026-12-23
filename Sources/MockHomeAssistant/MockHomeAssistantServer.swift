import Foundation
import Network
import os

/// Imitates the parts of Home Assistant's REST API that HA assistant uses.
///
/// Listens on a free port of this Mac only, controls nothing, and records what it was asked to do.
public final class MockHomeAssistantServer: Sendable {
    public struct Call: Equatable, Sendable {
        /// For example `light.toggle`.
        public let action: String
        /// The JSON body as received.
        public let body: String

        public init(action: String, body: String) {
            self.action = action
            self.body = body
        }
    }

    private struct State {
        var calls: [Call] = []
        var requestCount = 0
        var overrides: [String: MockResponse] = [:]
    }

    /// The only token the mock accepts.
    public static let token = "mock-token"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "mock-home-assistant")
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let onCall: @Sendable (Call) -> Void

    public init(onCall: @escaping @Sendable (Call) -> Void = { _ in }) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        self.listener = try NWListener(using: parameters)
        self.onCall = onCall
    }

    /// Starts listening.
    /// - Returns: the server's address, for example `http://127.0.0.1:50505`.
    public func start() async throws -> String {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.receive(on: connection, buffer: Data())
        }
        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready: return "http://127.0.0.1:\(listener.port?.rawValue ?? 0)"
            case .failed(let error): throw error
            default: continue
            }
        }
        throw CancellationError()
    }

    public func stop() {
        listener.cancel()
    }

    /// Actions received so far, in order.
    public var calls: [Call] { state.withLock { $0.calls } }

    /// All requests, including those that were refused.
    public var requestCount: Int { state.withLock { $0.requestCount } }

    /// Answers requests for a path with a fixed response, to play failures.
    public func respond(to path: String, with response: MockResponse) {
        state.withLock { $0.overrides[path] = response }
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) {
            [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            let received = buffer + (data ?? Data())
            if !HTTPRequest.canStart(with: received) {
                self.send(MockResponse(status: 400, body: "400: Bad Request"), on: connection)
            } else if let request = HTTPRequest(received) {
                self.answer(request, on: connection)
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: received)
            }
        }
    }

    private func answer(_ request: HTTPRequest, on connection: NWConnection) {
        let response = response(to: request)
        let delay = DispatchTimeInterval.milliseconds(Int(response.delay / .milliseconds(1)))
        queue.asyncAfter(deadline: .now() + delay) {
            self.send(response, on: connection)
        }
    }

    private func send(_ response: MockResponse, on connection: NWConnection) {
        guard !response.isDropped else { return connection.cancel() }
        connection.send(content: response.data, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func response(to request: HTTPRequest) -> MockResponse {
        let override = state.withLock { state in
            state.requestCount += 1
            return state.overrides[request.path]
        }
        guard request.headers["authorization"] == "Bearer \(Self.token)" else {
            return MockResponse(status: 401, body: "401: Unauthorized")
        }
        if request.method == "POST", request.path.hasPrefix(MockHome.servicesPrefix) {
            record(request)
        }
        return override ?? MockHome.response(to: request)
    }

    private func record(_ request: HTTPRequest) {
        let action = String(request.path.dropFirst(MockHome.servicesPrefix.count)).replacing("/", with: ".")
        let call = Call(action: action, body: String(decoding: request.body, as: UTF8.self))
        state.withLock { $0.calls.append(call) }
        onCall(call)
    }
}
