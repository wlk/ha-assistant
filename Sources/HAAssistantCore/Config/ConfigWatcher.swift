import CoreServices
import Foundation

/// Reports changes to the config file, however an editor makes them: in place or by replacing it.
@MainActor
public final class ConfigWatcher {
    /// Collects the several events one save causes.
    private static let latency: CFTimeInterval = 0.2

    private let fileURL: URL
    private let onChange: @MainActor () -> Void
    /// The file itself, if `fileURL` is a symbolic link. It may not exist yet.
    private var target: URL
    private var stream: FSEventStreamRef?

    /// - Returns: nil if macOS does not provide an event stream. The app then works without live reload.
    public init?(fileURL: URL, onChange: @escaping @MainActor () -> Void) {
        self.fileURL = fileURL
        self.target = Self.target(of: fileURL)
        self.onChange = onChange
        guard start() else { return nil }
    }

    /// Watches the folder of the file and that of the link, which can be different ones.
    private func start() -> Bool {
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let folders = Set([fileURL, target].map { $0.deletingLastPathComponent().path })
        let flags =
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagWatchRoot
        guard
            let stream = FSEventStreamCreate(
                nil, handleFileEvents, &context, Array(folders) as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency, FSEventStreamCreateFlags(flags))
        else { return false }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        return FSEventStreamStart(stream)
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    isolated deinit {
        stop()
    }

    /// Streams cover whole folder trees. Only the config file is of interest, and its folder: if that is moved
    /// or replaced, macOS does not mention the files in it.
    fileprivate func handle(_ paths: [String]) {
        let changed = Set(paths.map { ($0 as NSString).lastPathComponent })
        let relevant = [fileURL, target].flatMap { [$0, $0.deletingLastPathComponent()] }.map(\.lastPathComponent)
        guard !changed.isDisjoint(with: relevant) else { return }
        followLink()
        onChange()
    }

    private static func target(of url: URL) -> URL {
        let resolved = url.resolvingSymlinksInPath()
        // Still a link? Then it leads to a file that does not exist.
        guard let missing = try? FileManager.default.destinationOfSymbolicLink(atPath: resolved.path) else {
            return resolved
        }
        return URL(fileURLWithPath: missing, relativeTo: resolved.deletingLastPathComponent()).standardizedFileURL
    }

    /// Moves on if the link leads to another file now.
    private func followLink() {
        let current = Self.target(of: fileURL)
        guard current != target else { return }
        target = current
        stop()
        if !start() { Log.app.error("Changes to the config file are no longer noticed.") }
    }
}

private func handleFileEvents(
    _: ConstFSEventStreamRef,
    info: UnsafeMutableRawPointer?,
    _: Int,
    paths: UnsafeMutableRawPointer,
    _: UnsafePointer<FSEventStreamEventFlags>,
    _: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let watcherAddress = UInt(bitPattern: info)
    let changed = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
    // The stream delivers on the main queue.
    MainActor.assumeIsolated {
        guard let info = UnsafeRawPointer(bitPattern: watcherAddress) else { return }
        Unmanaged<ConfigWatcher>.fromOpaque(info).takeUnretainedValue().handle(changed)
    }
}
