// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WakeRelayCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "WakeRelayCore", targets: ["WakeRelayCore"])
    ],
    targets: [
        .target(
            name: "WakeRelayCore",
            path: "WakeRelay/Core"
        ),
        .testTarget(
            name: "WakeRelayCoreTests",
            dependencies: ["WakeRelayCore"],
            path: "WakeRelayCoreTests"
        )
    ]
)

