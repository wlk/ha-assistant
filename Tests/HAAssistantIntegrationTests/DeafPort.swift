import Foundation

/// A port on this Mac where connecting takes forever, as with a server that cannot be reached: the queue of
/// connections waiting to be accepted is full, and nobody accepts any.
final class DeafPort {
    /// macOS lets a few more wait than `listen` asks for.
    private static let mostConnections = 16
    private static let patienceInMilliseconds: Int32 = 100

    let origin: String
    private let sockets: [Int32]

    init() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = Self.loopback(port: 0)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, Self.addressLength) }
        }
        guard bound == 0, listen(listener, 1) == 0 else { throw POSIXError(.EADDRNOTAVAIL) }
        var length = Self.addressLength
        _ = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &length) }
        }
        let port = UInt16(bigEndian: address.sin_port)
        origin = "http://127.0.0.1:\(port)"
        sockets = [listener] + (try Self.fillQueue(of: port))
    }

    deinit {
        for descriptor in sockets { close(descriptor) }
    }

    /// Connects until a connection hangs, one at a time. While several are opening at once, macOS makes room by
    /// resetting some of them, and a client would see a server that hangs up instead of one that does not answer.
    private static func fillQueue(of port: UInt16) throws -> [Int32] {
        var waiting: [Int32] = []
        while waiting.count < mostConnections {
            let descriptor = try startConnecting(to: port)
            waiting = waiting + [descriptor]
            var connection = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            if poll(&connection, 1, patienceInMilliseconds) == 0 { return waiting }
        }
        for descriptor in waiting { close(descriptor) }
        throw POSIXError(.EADDRNOTAVAIL)
    }

    private static let addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)

    private static func loopback(port: UInt16) -> sockaddr_in {
        sockaddr_in(
            sin_len: UInt8(addressLength), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian,
            sin_addr: in_addr(s_addr: INADDR_LOOPBACK.bigEndian), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
    }

    private static func startConnecting(to port: UInt16) throws -> Int32 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.EMFILE) }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var address = loopback(port: port)
        _ = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, addressLength) }
        }
        return descriptor
    }
}
