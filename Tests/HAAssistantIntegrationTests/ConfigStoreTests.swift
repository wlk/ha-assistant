import Foundation
import HAAssistantCore
import TestSupport
import Testing

@Suite("Config file on disk")
struct ConfigStoreTests {
    private let folder: TemporaryDirectory
    private let sample = AppConfig(
        server: ServerConfig(url: "http://ha.local:8123", token: "secret"),
        shortcuts: [Shortcut(name: "Desk", keys: "ctrl+l", action: "light.toggle")])

    init() throws {
        folder = try TemporaryDirectory()
    }

    @Test("a missing file is not an error")
    func missingFile() throws {
        #expect(try ConfigStore(fileURL: folder.file("config.json")).load() == nil)
    }

    @Test("saves and loads, creating private folders on the way")
    func savesAndLoads() throws {
        let file = folder.file("new/deep/config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(sample)
        #expect(try store.load() == sample)
        #expect(try permissions(of: file) == 0o600)
        #expect(try permissions(of: file.deletingLastPathComponent()) == 0o700)
    }

    @Test("replaces an existing file, closes its permissions and leaves nothing else behind")
    func replacesFile() throws {
        let file = folder.file("config.json")
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)

        let store = ConfigStore(fileURL: file)
        try store.save(sample)
        #expect(try store.load() == sample)
        #expect(try permissions(of: file) == 0o600)
        #expect(folder.contents == ["config.json"])
    }

    @Test("writes through a symbolic link, so the file can live in a dotfiles folder")
    func keepsSymlink() throws {
        let real = folder.file("dotfiles.json")
        let link = folder.file("config.json")
        try Data("{}".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        try ConfigStore(fileURL: link).save(sample)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(try ConfigStore(fileURL: real).load() == sample)
    }

    @Test("a link that leads nowhere is reported and left alone")
    func danglingLink() throws {
        let link = folder.file("config.json")
        let missing = folder.file("not-mounted/config.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: missing)
        #expect(throws: ConfigError.unreadable("It is a link to a file that does not exist.")) {
            try ConfigStore(fileURL: link).load()
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == missing.path)
    }

    @Test(
        "closes a file that others could read, and leaves private ones as they are",
        arguments: [(0o644, 0o600), (0o640, 0o600), (0o604, 0o600), (0o600, 0o600), (0o400, 0o400)])
    func closesReadableFile(before: Int, after: Int) throws {
        let file = folder.file("config.json")
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: before], ofItemAtPath: file.path)
        _ = try ConfigStore(fileURL: file).load()
        #expect(try permissions(of: file) == after)
    }

    @Test("a failed save reports the reason and keeps the old file")
    func failedSaveKeepsOldFile() throws {
        let store = ConfigStore(fileURL: folder.file("config.json"))
        try store.save(sample)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)

        #expect(throws: ConfigError.self) { try store.save(AppConfig()) }
        #expect(try store.load() == sample)
        #expect(folder.contents == ["config.json"])
    }

    @Test("reports a file that cannot be read")
    func unreadableFile() throws {
        let directory = folder.file("config.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        #expect {
            try ConfigStore(fileURL: directory).load()
        } throws: { error in
            if case .unreadable = error as? ConfigError { true } else { false }
        }
    }

    @Test("reports broken JSON and does not touch it")
    func brokenFile() throws {
        let file = folder.file("config.json")
        try Data(#"{"shortcuts": ["#.utf8).write(to: file)
        #expect(throws: ConfigError.self) { try ConfigStore(fileURL: file).load() }
        #expect(try String(contentsOf: file, encoding: .utf8) == #"{"shortcuts": ["#)
    }
}
