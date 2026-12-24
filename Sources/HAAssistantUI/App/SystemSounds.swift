import AppKit
import HAAssistantCore
import UniformTypeIdentifiers

/// The sounds of this Mac. Tests replace them, so that they stay quiet.
protocol SoundPlaying {
    /// In alphabetical order.
    var names: [String] { get }
    /// Plays the alert sound if there is no such sound.
    func play(_ sound: Sound)
}

/// Unlike the sound of a notification, these need no permission.
final class SystemSounds: SoundPlaying {
    /// Where macOS keeps sounds. If two have the same name, the first one counts.
    private static let folders = [
        URL.libraryDirectory, URL(filePath: "/Library"), URL(filePath: "/System/Library"),
    ].map { $0.appending(path: "Sounds") }

    private let folders: [URL]
    private let beep: () -> Void
    /// Kept while it can be heard.
    private var playing: NSSound?

    init(folders: [URL] = SystemSounds.folders, beep: @escaping () -> Void = { NSSound.beep() }) {
        self.folders = folders
        self.beep = beep
    }

    /// Without files called "none" or "alert", because these words mean something else in the config file.
    var names: [String] {
        Set(files.map(Self.name)).filter(Self.isName)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func play(_ sound: Sound) {
        switch sound.available(among: names) {
        case .silent: break
        case .alert: beep()
        case .named(let name): if !playFile(named: name) { beep() }
        case nil:
            Log.app.error("No sound “\(sound.rawValue, privacy: .private)”. Using the alert sound.")
            beep()
        }
    }

    func file(named name: String) -> URL? {
        files.first { Self.name(of: $0) == name }
    }

    /// `NSSound(named:)` does not know every kind of file that it can play, for example `.caf`.
    private func playFile(named name: String) -> Bool {
        playing?.stop()
        playing = file(named: name).flatMap { NSSound(contentsOf: $0, byReference: true) }
        return playing?.play() ?? false
    }

    /// Read each time, because sounds come and go. A folder that does not exist has none.
    private var files: [URL] {
        folders.flatMap { folder in
            let contents = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            return (contents ?? []).filter {
                UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) ?? false
            }
        }
    }

    /// Not a comparison with `==`, which only looks at the text and takes a sound called "none" for silence.
    private static func isName(_ text: String) -> Bool {
        if case .named = Sound(rawValue: text) { true } else { false }
    }

    private static func name(of file: URL) -> String {
        file.deletingPathExtension().lastPathComponent
    }
}
