// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClaudeKarte",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "ClaudeKarte", targets: ["ClaudeKarte"]),
        .library(name: "KarteCore", targets: ["KarteCore"]),
    ],
    targets: [
        .target(
            name: "KarteCore",
            path: "Sources/KarteCore"
        ),
        .executableTarget(
            name: "ClaudeKarte",
            dependencies: ["KarteCore"],
            path: "Sources/ClaudeKarte"
        ),
        .testTarget(
            name: "KarteCoreTests",
            dependencies: ["KarteCore"],
            path: "Tests/KarteCoreTests"
        ),
        .testTarget(
            name: "ClaudeKarteTests",
            dependencies: ["ClaudeKarte", "KarteCore"],
            path: "Tests/ClaudeKarteTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
