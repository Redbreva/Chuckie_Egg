// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ChuckieEgg",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ChuckieEggCore", targets: ["ChuckieEggCore"]),
        .executable(name: "ChuckieEggApp", targets: ["ChuckieEggApp"]),
    ],
    targets: [
        .target(
            name: "ChuckieEggCore",
            path: "Sources/ChuckieEggCore"
        ),
        .executableTarget(
            name: "ChuckieEggApp",
            dependencies: ["ChuckieEggCore"],
            path: "Sources/ChuckieEggApp"
        ),
        .testTarget(
            name: "ChuckieEggCoreTests",
            dependencies: ["ChuckieEggCore"],
            path: "Tests/ChuckieEggCoreTests"
        ),
    ]
)
