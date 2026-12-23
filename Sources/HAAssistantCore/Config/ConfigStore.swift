import Foundation

/// Reads and writes the config file.
public struct ConfigStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// - Returns: nil if there is no file yet.
    public func load() throws(ConfigError) -> AppConfig? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            // Saving would replace a link that leads nowhere, for example to a volume that is not mounted.
            guard !isLink else { throw .unreadable("It is a link to a file that does not exist.") }
            return nil
        } catch {
            throw .unreadable(error.localizedDescription)
        }
        closeToOthers()
        return try AppConfig.decode(from: data)
    }

    private var isLink: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: fileURL.path)) != nil
    }

    /// A file written by hand is usually readable by everyone on the Mac, but this one holds the access token.
    private func closeToOthers() {
        var status = stat()
        guard stat(fileURL.path, &status) == 0, status.st_mode & (S_IRWXG | S_IRWXO) != 0 else { return }
        if chmod(fileURL.path, S_IRUSR | S_IWUSR) != 0 {
            Log.app.error("Other users can read the config file, and its permissions cannot be changed.")
        }
    }

    /// Replaces the file in one step, so a crash cannot leave half of it. Only the user can read the
    /// result, because it contains the access token.
    public func save(_ config: AppConfig) throws(ConfigError) {
        // A symbolic link stays a link: the file it points to is replaced.
        let target = fileURL.resolvingSymlinksInPath()
        let folder = target.deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString)")
        do {
            let data = try config.encoded()
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Self.writePrivately(data, to: temporary)
            guard rename(temporary.path, target.path) == 0 else { throw Self.posixError() }
        } catch {
            unlink(temporary.path)
            throw .unwritable(error.localizedDescription)
        }
    }

    /// Creates the file with its final permissions. Setting them afterwards would leave a moment in
    /// which others can open it.
    private static func writePrivately(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
    }

    private static func posixError() -> any Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
