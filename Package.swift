// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TintChord",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TintChord", targets: ["TintChord"])],
    targets: [
        .target(name: "ChordKit"),
        .executableTarget(name: "TintChord", dependencies: ["ChordKit"]),
        .testTarget(name: "ChordKitTests", dependencies: ["ChordKit"])
    ]
)
