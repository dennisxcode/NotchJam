// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchJam",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "NotchJamCore"),
        .executableTarget(name: "NotchJam", dependencies: ["NotchJamCore"]),
        .executableTarget(name: "BeatCheck", dependencies: ["NotchJamCore"]),
        .testTarget(name: "NotchJamCoreTests", dependencies: ["NotchJamCore"]),
    ],
    swiftLanguageModes: [.v5]
)
