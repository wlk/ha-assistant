import Foundation

/// Where this launch keeps its configuration.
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

    /// Debug builds keep out of the way of the installed app.
    private static var folderName: String {
        #if DEBUG
            "HA assistant (Debug)"
        #else
            "HA assistant"
        #endif
    }
}
