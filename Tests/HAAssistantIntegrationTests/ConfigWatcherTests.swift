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

    private func watch(_ url: URL) async throws -> ConfigWatcher {
        // Otherwise events of the setup can arrive later and count as the change a test waits for.
        try await Task.sleep(for: .milliseconds(100))
        let changes = changes
        return try #require(ConfigWatcher(fileURL: url) { changes.value += 1 })
    }

    @Test("notices an edit in place, a replacement, a deletion and a new file")
    func noticesEveryKindOfChange() async throws {
        let watcher = try await watch(file)
        defer { watcher.stop() }

        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data(#"{"version":1}"#.utf8))
        try handle.close()
        #expect(await eventually { changes.value >= 1 })

        var seen = changes.value
        try ConfigStore(fileURL: file).save(AppConfig())
        #expect(await eventually { changes.value > seen })

        seen = changes.value
        try FileManager.default.removeItem(at: file)
        #expect(await eventually { changes.value > seen })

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
        let watcher = try await watch(current.appending(path: "config.json"))
        defer { watcher.stop() }
        try FileManager.default.moveItem(at: current, to: folder.file("old"))
        try FileManager.default.moveItem(at: other, to: current)
        #expect(await eventually { changes.value >= 1 })

        // Further events of the move arrive within the 0.2 seconds for which the watcher collects them.
        try await Task.sleep(for: .milliseconds(400))
        let seen = changes.value
        try Data(#"{"version":1}"#.utf8).write(to: current.appending(path: "config.json"))
        #expect(await eventually { changes.value > seen })
    }

    @Test(
        "notices when the file a link leads to changes, or appears later",
        arguments: [(true, true), (true, false), (false, false)])
    func followsLink(isAbsolute: Bool, isThere: Bool) async throws {
        let elsewhere = try TemporaryDirectory()
        let real = elsewhere.file("ha.json")
        let link = folder.file("linked.json")
        let relative = "../\(elsewhere.url.lastPathComponent)/ha.json"
        try FileManager.default.createSymbolicLink(
            atPath: link.path, withDestinationPath: isAbsolute ? real.path : relative)
        if isThere { try Data("{}".utf8).write(to: real) }

        let watcher = try await watch(link)
        defer { watcher.stop() }
        try Data(#"{"version":1}"#.utf8).write(to: real)
        #expect(await eventually { changes.value >= 1 })
    }

    @Test("notices when the link is pointed at another file, and watches that one from then on")
    func followsChangedLink() async throws {
        let (first, second) = (try TemporaryDirectory(), try TemporaryDirectory())
        let link = folder.file("linked.json")
        for place in [first, second] { try Data("{}".utf8).write(to: place.file("ha.json")) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first.file("ha.json"))
        let watcher = try await watch(link)
        defer { watcher.stop() }

        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second.file("ha.json"))
        #expect(await eventually { changes.value >= 1 })

        let seen = changes.value
        #expect(
            await eventually {
                // Written at each look, because the watcher may not have moved to the new place yet.
                try? Data(#"{"version":1}"#.utf8).write(to: second.file("ha.json"))
                return changes.value > seen
            })
    }
}
