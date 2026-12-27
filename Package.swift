// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LaunchdManager",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that can be tested without a UI: parsing, state rules, launchctl calls.
        .target(name: "LaunchdCore"),
        .executableTarget(name: "LaunchdManager", dependencies: ["LaunchdCore"]),
        .testTarget(name: "LaunchdCoreTests", dependencies: ["LaunchdCore"]),
    ]
)
