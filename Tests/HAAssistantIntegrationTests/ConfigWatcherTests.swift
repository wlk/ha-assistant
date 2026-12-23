import Foundation
import HAAssistantCore
import TestSupport
import Testing

@MainActor
@Suite("Watching the config file")
struct ConfigWatcherTests {
    private final class Counter {
        var value = 0
    }

    private let folder: TemporaryDirectory
    private let file: URL
    private let changes = Counter()

    init() throws {
        folder = try TemporaryDirectory()
        file = folder.file("config.json")
        try Data("{}".utf8).write(to: file)
    }

    private func watch(_ url: URL) throws -> ConfigWatcher {
        let changes = changes
        return try #require(ConfigWatcher(fileURL: url) { changes.value += 1 })
    }

    @Test("notices an edit in place, a replacement and a new file")
    func noticesEveryKindOfChange() async throws {
        let watcher = try watch(file)
        defer { watcher.stop() }

        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data(#"{"version":1}"#.utf8))
        try handle.close()
        #expect(await eventually { changes.value >= 1 })

        var seen = changes.value
        try ConfigStore(fileURL: file).save(AppConfig())
        #expect(await eventually { changes.value > seen })

        try FileManager.default.removeItem(at: file)
        seen = changes.value
        try Data("{}".utf8).write(to: file)
        #expect(await eventually { changes.value > seen })
    }

    @Test("notices when the whole folder is replaced, and later edits in the new one")
    func noticesReplacedFolder() async throws {
        let (current, other) = (folder.file("current"), folder.file("other"))
        for place in [current, other] {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: place.appending(path: "config.json"))
        }
        let watcher = try watch(current.appending(path: "config.json"))
        defer { watcher.stop() }
        // Events of the setup above may still arrive.
        try await Task.sleep(for: .seconds(1))
        var seen = changes.value
        try FileManager.default.moveItem(at: current, to: folder.file("old"))
        try FileManager.default.moveItem(at: other, to: current)
        #expect(await eventually { changes.value > seen })

        try await Task.sleep(for: .seconds(1))
        seen = changes.value
        try Data(#"{"version":1}"#.utf8).write(to: current.appending(path: "config.json"))
        #expect(await eventually { changes.value > seen })
    }

    @Test("follows a symbolic link to the real file")
    func followsSymlink() async throws {
        let elsewhere = try TemporaryDirectory()
        let real = elsewhere.file("ha.json")
        let link = folder.file("linked.json")
        try Data("{}".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let watcher = try watch(link)
        defer { watcher.stop() }
        try Data(#"{"version":1}"#.utf8).write(to: real)
        #expect(await eventually { changes.value >= 1 })
    }

    @Test("notices when the file a link leads to appears later", arguments: [true, false])
    func followsDanglingLink(isAbsolute: Bool) async throws {
        let elsewhere = try TemporaryDirectory()
        let real = elsewhere.file("ha.json")
        let link = folder.file("linked.json")
        let relative = "../\(elsewhere.url.lastPathComponent)/ha.json"
        try FileManager.default.createSymbolicLink(
            atPath: link.path, withDestinationPath: isAbsolute ? real.path : relative)

        let watcher = try watch(link)
        defer { watcher.stop() }
        try Data("{}".utf8).write(to: real)
        #expect(await eventually { changes.value >= 1 })
    }

    @Test("notices when the link is pointed at another file, and watches that one from then on")
    func followsChangedLink() async throws {
        let (first, second) = (try TemporaryDirectory(), try TemporaryDirectory())
        let link = folder.file("linked.json")
        for place in [first, second] { try Data("{}".utf8).write(to: place.file("ha.json")) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first.file("ha.json"))
        let watcher = try watch(link)
        defer { watcher.stop() }

        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second.file("ha.json"))
        #expect(await eventually { changes.value >= 1 })

        let seen = changes.value
        #expect(
            await eventually {
                try? Data(#"{"version":1}"#.utf8).write(to: second.file("ha.json"))
                return changes.value > seen
            })
    }
}
