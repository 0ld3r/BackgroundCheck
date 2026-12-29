// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Wardflare",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")],
    targets: [
        .target(name: "WardflareCore"),
        .executableTarget(name: "Wardflare", dependencies: ["WardflareCore", .product(name: "Sparkle", package: "Sparkle")],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "WardflareTests", dependencies: ["Wardflare", "WardflareCore"]),
        .testTarget(name: "WardflareCoreTests", dependencies: ["WardflareCore"]),
    ]
)
