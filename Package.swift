// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Pocket",
    platforms: [.macOS(.v27)],
    targets: [
        .executableTarget(name: "Pocket"),
        .testTarget(name: "PocketTests", dependencies: ["Pocket"])
    ]
)
