import Foundation

/// Where this launch keeps its configuration, and which app it is.
struct LaunchOptions: Equatable {
    let configFile: URL

    /// - Parameter arguments: command line without the program name. `--config <path>` picks another file.
    init(
        arguments: [String] = Array(CommandLine.arguments.dropFirst()),
        applicationSupport: URL = .applicationSupportDirectory
    ) {
        let position = arguments.firstIndex(of: "--config").map { $0 + 1 }
        if let position, arguments.indices.contains(position) {
            configFile = URL(fileURLWithPath: (arguments[position] as NSString).expandingTildeInPath)
        } else {
            configFile = applicationSupport.appending(path: Self.folderName).appending(path: "config.json")
        }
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
