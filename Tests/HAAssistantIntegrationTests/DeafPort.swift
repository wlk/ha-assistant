import Foundation

/// A port on this Mac where connecting takes forever, as with a server that cannot be reached: the queue of
/// connections waiting to be accepted is full, and nobody accepts any.
final class DeafPort {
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
        sockets = [listener] + (0..<12).map { _ in Self.startConnecting(to: port) }
    }

    deinit {
        for descriptor in sockets { close(descriptor) }
    }

    private static let addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)

    private static func loopback(port: UInt16) -> sockaddr_in {
        sockaddr_in(
            sin_len: UInt8(addressLength), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian,
            sin_addr: in_addr(s_addr: INADDR_LOOPBACK.bigEndian), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
    }

    private static func startConnecting(to port: UInt16) -> Int32 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var address = loopback(port: port)
        _ = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, addressLength) }
        }
        return descriptor
    }
}
