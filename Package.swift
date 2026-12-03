// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TwentyTwenty",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TwentyCore"),
        .executableTarget(name: "TwentyTwenty", dependencies: ["TwentyCore"]),
        .testTarget(name: "TwentyCoreTests", dependencies: ["TwentyCore"]),
    ]
)
