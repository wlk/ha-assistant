import Foundation
import HAAssistantCore
import TestSupport
import Testing

@testable import HAAssistantUI

/// Nothing here can be heard: the alert sound is replaced, and the files hold no sound.
@Suite("Sounds")
struct SystemSoundsTests {
    private let user: TemporaryDirectory
    private let system: TemporaryDirectory
    private let beeps = Counter()
    private let sounds: SystemSounds

    init() throws {
        user = try TemporaryDirectory()
        system = try TemporaryDirectory()
        let missing = user.file("missing")
        sounds = SystemSounds(folders: [user.url, missing, system.url]) { [beeps] in beeps.value += 1 }
        for file in [
            user.file("gong.caf"), user.file("Ping.wav"), user.file("notes.txt"), user.file(".hidden.aiff"),
            system.file("Ping.aiff"), system.file("Basso.aiff"),
        ] {
            try Data().write(to: file)
        }
    }

    @Test("lists every sound once, in alphabetical order, and nothing else")
    func names() {
        #expect(sounds.names == ["Basso", "gong", "Ping"])
    }

    @Test("leaves out names that mean something else in the config file")
    func specialNames() throws {
        for name in ["Alert.aiff", "none.wav"] { try Data().write(to: user.file(name)) }
        #expect(sounds.names == ["Basso", "gong", "Ping"])
    }

    @Test("the user's own sound wins over one of macOS with the same name")
    func order() {
        #expect(sounds.file(named: "Ping")?.lastPathComponent == "Ping.wav")
        #expect(sounds.file(named: "Basso")?.lastPathComponent == "Basso.aiff")
        #expect(sounds.file(named: "Gone") == nil)
    }

    @Test(
        "plays the alert sound instead of one that is missing or broken",
        arguments: [(.silent, 0), (.alert, 1), (.named("Gone"), 1), (.named("Basso"), 1)] as [(Sound, Int)])
    func fallback(sound: Sound, expected: Int) {
        sounds.play(sound)
        #expect(beeps.value == expected)
    }

    @Test("finds the sounds that come with macOS")
    func realSounds() {
        #expect(SystemSounds().names.contains("Glass"))
    }
}
