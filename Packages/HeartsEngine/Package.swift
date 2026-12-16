// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "HeartsEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HeartsEngine", targets: ["HeartsEngine"]),
    ],
    targets: [
        .target(name: "HeartsEngine"),
        .testTarget(name: "HeartsEngineTests", dependencies: ["HeartsEngine"]),
    ]
)
