// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LanMouse",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "LanMouseApp", targets: ["LanMouseApp"]),
        .library(name: "LanMouseIPC", targets: ["LanMouseIPC"]),
    ],
    targets: [
        // IPC transport + shared models — no UI dependencies
        .target(
            name: "LanMouseIPC",
            path: "Sources/LanMouseIPC"
        ),
        // SwiftUI application
        .executableTarget(
            name: "LanMouseApp",
            dependencies: ["LanMouseIPC"],
            path: "Sources/LanMouseApp",
            resources: [
                .process("Assets.xcassets"),
            ]
        ),
        // Unit tests for IPC types
        .testTarget(
            name: "LanMouseIPCTests",
            dependencies: ["LanMouseIPC"],
            path: "Tests/LanMouseIPCTests"
        ),
    ]
)
