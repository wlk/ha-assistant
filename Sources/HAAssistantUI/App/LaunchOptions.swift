import Foundation

/// Where this launch keeps its configuration, and which app it is.
enum LaunchOptions {
    /// - Parameter arguments: command line without the program name. `--config <path>` picks another file.
    static func configFile(
        arguments: [String] = Array(CommandLine.arguments.dropFirst()),
        applicationSupport: URL = .applicationSupportDirectory
    ) -> URL {
        if let path = arguments.drop(while: { $0 != "--config" }).dropFirst().first {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return applicationSupport.appending(path: folderName).appending(path: "config.json")
    }

    /// Tells this app from others. An executable that was started without its bundle counts as the same app.
    static func identifier(ofBundle identifier: String? = Bundle.main.bundleIdentifier) -> String {
        identifier ?? defaultIdentifier
    }

    // Debug builds keep out of the way of the installed app.
    #if DEBUG
        private static let folderName = "HA assistant (Debug)"
        private static let defaultIdentifier = "io.github.wlk.ha-assistant.debug"
    #else
        private static let folderName = "HA assistant"
        private static let defaultIdentifier = "io.github.wlk.ha-assistant"
    #endif
}
