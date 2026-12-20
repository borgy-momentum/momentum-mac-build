// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Momentum",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Momentum", path: "Sources/Momentum")
    ]
)
