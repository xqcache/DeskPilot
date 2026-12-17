// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DeskPilot",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DeskPilot", targets: ["DeskPilot"])],
    targets: [
        .executableTarget(name: "DeskPilot"),
        .testTarget(name: "DeskPilotTests", dependencies: ["DeskPilot"])
    ]
)
