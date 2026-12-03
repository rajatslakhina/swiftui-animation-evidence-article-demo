// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AnimationEvidence",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AnimationEvidence", targets: ["AnimationEvidence"])
    ],
    targets: [
        .target(name: "AnimationEvidence"),
        .testTarget(name: "AnimationEvidenceTests", dependencies: ["AnimationEvidence"])
    ]
)
