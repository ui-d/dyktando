// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Dyktando",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DyktandoCore", targets: ["DyktandoCore"]),
        .executable(name: "Dyktando", targets: ["Dyktando"]),
        .executable(name: "dyktando-spike", targets: ["dyktando-spike"]),
        .executable(name: "dyktando-history", targets: ["dyktando-history"]),
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "DyktandoCore",
            dependencies: [
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ]
        ),
        .executableTarget(
            name: "Dyktando",
            dependencies: ["DyktandoCore"]
        ),
        .executableTarget(
            name: "dyktando-spike",
            dependencies: ["DyktandoCore"]
        ),
        .executableTarget(
            name: "dyktando-history",
            dependencies: ["DyktandoCore"]
        ),
        .testTarget(
            name: "DyktandoCoreTests",
            dependencies: ["DyktandoCore"]
        ),
    ]
)
