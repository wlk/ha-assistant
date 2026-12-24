// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HAAssistant",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "HAAssistant", targets: ["HAAssistant"]),
        .executable(name: "mock-home-assistant", targets: ["MockHomeAssistantCLI"]),
    ],
    targets: [
        // Logic without AppKit: configuration, key parsing, Home Assistant client, shortcut engine.
        .target(name: "HAAssistantCore"),
        // Menu bar item, settings window, notifications, sounds, Carbon hot keys.
        .target(
            name: "HAAssistantUI",
            dependencies: ["HAAssistantCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(name: "HAAssistant", dependencies: ["HAAssistantUI"]),

        // Loopback stand-in for Home Assistant. Never part of the app.
        .target(name: "MockHomeAssistant"),
        .executableTarget(name: "MockHomeAssistantCLI", dependencies: ["MockHomeAssistant"]),

        // Fakes and helpers shared by the test targets.
        .target(name: "TestSupport", dependencies: ["HAAssistantCore"], path: "Tests/TestSupport"),
        .testTarget(name: "HAAssistantCoreTests", dependencies: ["HAAssistantCore", "TestSupport"]),
        .testTarget(
            name: "HAAssistantUITests",
            dependencies: ["HAAssistantUI", "HAAssistantCore", "TestSupport"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "HAAssistantIntegrationTests",
            dependencies: ["HAAssistantUI", "HAAssistantCore", "MockHomeAssistant", "TestSupport"]
        ),
    ]
)
