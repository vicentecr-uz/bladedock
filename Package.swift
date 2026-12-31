// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BladeDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "BladeDockCore", targets: ["BladeDockCore"]),
        .executable(name: "BladeDock", targets: ["BladeDockApp"])
    ],
    targets: [
        .target(
            name: "BladeDockCore",
            path: "Sources/BladeDockCore"
        ),
        .executableTarget(
            name: "BladeDockApp",
            dependencies: ["BladeDockCore"],
            path: "Sources/BladeDockApp"
        ),
        .testTarget(
            name: "BladeDockAppTests",
            dependencies: ["BladeDockApp"]
        ),
        .testTarget(
            name: "BladeDockCoreTests",
            dependencies: ["BladeDockCore"],
            path: "Tests/BladeDockCoreTests"
        )
    ]
)
