// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KorobkaKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KorobkaCore", targets: ["KorobkaCore"]),
        .library(name: "KorobkaEngine", targets: ["KorobkaEngine"]),
    ],
    targets: [
        .target(name: "KorobkaCore"),
        .target(name: "KorobkaEngine", dependencies: ["KorobkaCore"]),
        .executableTarget(name: "sign-update", dependencies: ["KorobkaCore"], path: "Sources/SignUpdate"),
        .target(name: "TestSupport", path: "Tests/Support"),
        .testTarget(name: "KorobkaCoreTests", dependencies: ["KorobkaCore", "TestSupport"]),
        .testTarget(name: "KorobkaEngineTests", dependencies: ["KorobkaEngine", "TestSupport"]),
    ]
)
