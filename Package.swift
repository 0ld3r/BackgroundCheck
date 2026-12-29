// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Wardflare",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "WardflareCore"),
        .executableTarget(name: "Wardflare", dependencies: ["WardflareCore"]),
        .testTarget(name: "WardflareTests", dependencies: ["Wardflare", "WardflareCore"]),
        .testTarget(name: "WardflareCoreTests", dependencies: ["WardflareCore"]),
    ]
)
