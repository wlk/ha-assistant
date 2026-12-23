import Foundation
import os

/// Sends one HTTP request. Tests replace it, so the client can be checked without a network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Sends each request over its own short-lived connection.
///
/// Shortcuts are pressed minutes or hours apart. A connection kept alive that long may be dead by then,
/// for example after sleep, and the first key press would fail. A fresh one costs a few milliseconds
/// and leaves nothing open while the app is idle.
struct URLSessionTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let session = URLSession(configuration: Self.configuration(for: request))
        defer { session.finishTasksAndInvalidate() }

        let observer = RequestObserver()
        do {
            let (data, response) = try await session.data(for: request, delegate: observer)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        } catch let error as URLError
            where observer.isUnsent && [.timedOut, .networkConnectionLost].contains(error.code)
        {
            // Tells "nobody there" from "no answer". Only in the second case the action may have run.
            throw URLError(.cannotConnectToHost)
        }
    }

    static func configuration(for request: URLRequest) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        // Limits the whole exchange. The request's own timeout restarts with every received byte.
        configuration.timeoutIntervalForResource = request.timeoutInterval
        // A server on this Mac is never behind a proxy. For all others the system's settings apply.
        if let url = request.url, (try? ServerAddress(parsing: url.absoluteString))?.isLoopback == true {
            configuration.connectionProxyDictionary = [:]
        }
        return configuration
    }
}

private final class RequestObserver: NSObject, URLSessionTaskDelegate {
    private let unsent = OSAllocatedUnfairLock(initialState: false)

    /// True only if it is certain that the server never saw the request.
    var isUnsent: Bool { unsent.withLock { $0 } }

    /// Following a redirect could hand the access token to another host, and turns POST into GET.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let wasSent = metrics.transactionMetrics.contains { $0.requestStartDate != nil }
        unsent.withLock { $0 = !wasSent }
    }
}
