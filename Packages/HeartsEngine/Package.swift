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
        // HintReports holds JSON files sent from the app's "Seems wrong?" button; tests read them by path.
        .testTarget(name: "HeartsEngineTests", dependencies: ["HeartsEngine"], exclude: ["HintReports"]),
    ]
)
