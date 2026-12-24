// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ChuckieEgg",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ChuckieEggCore", targets: ["ChuckieEggCore"]),
        .executable(name: "ChuckieEggApp", targets: ["ChuckieEggApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "ChuckieEggCore",
            dependencies: [
                .product(name: "BBCHighScores", package: "BBCGameKit"),
            ],
            path: "Sources/ChuckieEggCore"
        ),
        .executableTarget(
            name: "ChuckieEggApp",
            dependencies: [
                "ChuckieEggCore",
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCIconMask", package: "BBCGameKit"),
                .product(name: "BBCAppShell", package: "BBCGameKit"),
            ],
            path: "Sources/ChuckieEggApp"
        ),
        .testTarget(
            name: "ChuckieEggCoreTests",
            dependencies: ["ChuckieEggCore"],
            path: "Tests/ChuckieEggCoreTests"
        ),
    ]
)
