// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SoundPace",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v9), .tvOS(.v16), .visionOS(.v1)],
    products: [
        .library(name: "SoundPace", targets: ["SoundPace"]),
        .executable(name: "soundpace", targets: ["soundpace-cli"]),
    ],
    targets: [
        .target(name: "SoundPace"),
        .executableTarget(name: "soundpace-cli", dependencies: ["SoundPace"]),
        .executableTarget(name: "benchmark", dependencies: ["SoundPace"]),
        .testTarget(name: "SoundPaceTests", dependencies: ["SoundPace"]),
    ]
)
