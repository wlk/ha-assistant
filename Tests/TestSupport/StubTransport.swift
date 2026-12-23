import Foundation
import HAAssistantCore
import os

/// Answers requests from memory and records them. Nothing leaves the process.
public final class StubTransport: HTTPTransport {
    public typealias Handler = @Sendable (URLRequest) throws -> (status: Int, headers: [String: String], body: String)

    private let handler: Handler
    private let recorded = OSAllocatedUnfairLock<[URLRequest]>(initialState: [])

    public init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    /// The default answer to an action: one entity changed.
    public static let changed = #"[{"entity_id":"light.desk"}]"#

    public convenience init(status: Int = 200, headers: [String: String] = [:], body: String = StubTransport.changed) {
        self.init { _ in (status, headers, body) }
    }

    public convenience init(failure: URLError.Code) {
        self.init { _ in throw URLError(failure) }
    }

    public var requests: [URLRequest] { recorded.withLock { $0 } }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        recorded.withLock { $0 = $0 + [request] }
        let answer = try handler(request)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
        return (Data(answer.body.utf8), response)
    }
}
