// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Events",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Events"),
        .testTarget(name: "EventsTests", dependencies: ["Events"]),
    ],
    swiftLanguageModes: [.v6]
)
