import Foundation

/// The parts of an HTTP/1.1 request the mock looks at.
struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// False for anything but HTTP, such as a TLS handshake. Real servers answer that at once.
    static func canStart(with data: Data) -> Bool {
        data.first.map { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) } ?? true
    }

    /// - Returns: nil until the whole request has arrived.
    init?(_ data: Data) {
        guard let headEnd = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<headEnd.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3 else { return nil }

        let headers = lines.dropFirst().reduce(into: [String: String]()) { headers, line in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return }
            headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        let body = data[headEnd.upperBound...]
        guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }

        self.method = String(requestLine[0])
        self.path = String(requestLine[1])
        self.headers = headers
        self.body = Data(body)
    }
}

/// A canned answer.
public struct MockResponse: Sendable {
    let status: Int
    let headers: [String: String]
    let body: String
    let delay: Duration

    /// Closes the connection without an answer, as if the server had crashed.
    public static let dropped = MockResponse(status: 0)

    var isDropped: Bool { status == 0 }

    public init(status: Int = 200, headers: [String: String] = [:], body: String = "[]", delay: Duration = .zero) {
        self.status = status
        self.headers = headers
        self.body = body
        self.delay = delay
    }

    var data: Data {
        let fields = headers.merging([
            "Content-Length": String(body.utf8.count),
            "Content-Type": "application/json",
            "Connection": "close",
        ]) { own, _ in own }
        let head = fields.map { "\($0): \($1)\r\n" }.sorted().joined()
        return Data("HTTP/1.1 \(status) Mock\r\n\(head)\r\n\(body)".utf8)
    }
}
