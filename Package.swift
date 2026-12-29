// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BackgroundCheck",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BackgroundCheckCore"),
        .executableTarget(name: "BackgroundCheck", dependencies: ["BackgroundCheckCore"]),
        .testTarget(name: "BackgroundCheckTests", dependencies: ["BackgroundCheck", "BackgroundCheckCore"]),
        .testTarget(name: "BackgroundCheckCoreTests", dependencies: ["BackgroundCheckCore"]),
    ]
)
