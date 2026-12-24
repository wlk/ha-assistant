import Foundation
import HAAssistantCore
import TestSupport
import Testing

@Suite("Config file on disk")
struct ConfigStoreTests {
    private let folder: TemporaryDirectory
    private let sample = AppConfig(
        server: ServerConfig(url: "http://ha.test:8123", token: "secret"),
        shortcuts: [Shortcut(name: "Desk", keys: "ctrl+l", action: "light.toggle")])

    init() throws {
        folder = try TemporaryDirectory()
    }

    private func permissions(of url: URL) throws -> Int? {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue
    }

    /// Loading closes the permissions as well, so they are checked before.
    @Test("saves and loads, keeps file and folder private, and leaves nothing else behind")
    func savesAndLoads() throws {
        let file = folder.file("new/deep/config.json")
        let deep = file.deletingLastPathComponent()
        let store = ConfigStore(fileURL: file)
        try store.save(sample)
        #expect(try permissions(of: deep) == 0o700)
        #expect(try permissions(of: file) == 0o600)
        #expect(try store.load() == sample)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try store.save(AppConfig())
        #expect(try permissions(of: file) == 0o600)
        #expect(try store.load() == AppConfig())
        #expect(try FileManager.default.contentsOfDirectory(atPath: deep.path) == ["config.json"])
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
        "closes a file that others could read, even a broken one, and leaves private ones as they are",
        arguments: [("{ oops", 0o640, 0o600), ("{}", 0o604, 0o600), ("{}", 0o644, 0o600), ("{}", 0o400, 0o400)])
    func closesReadableFile(text: String, before: Int, after: Int) throws {
        let file = folder.file("config.json")
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: before], ofItemAtPath: file.path)
        let config = try? ConfigStore(fileURL: file).load()
        #expect(try permissions(of: file) == after)
        #expect(config == (text == "{}" ? AppConfig() : nil))
    }

    @Test("reports a file that can neither be read nor replaced, and leaves nothing behind")
    func unreadableFile() throws {
        let directory = folder.file("config.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        #expect {
            try ConfigStore(fileURL: directory).load()
        } throws: { error in
            if case .unreadable = error as? ConfigError { true } else { false }
        }
        #expect(throws: ConfigError.self) { try ConfigStore(fileURL: directory).save(sample) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["config.json"])
    }
}
