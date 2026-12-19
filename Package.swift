// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DualBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DualBar", path: "Sources/DualBar")
    ]
)
