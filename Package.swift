// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "MinecraftServerKit",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "MinecraftServerKit",
            targets: ["MinecraftServerKit"],
        ),
    ],
    targets: [
        .target(
            name: "MinecraftServerKit",
        ),
        .testTarget(
            name: "MinecraftServerKitTests",
            dependencies: ["MinecraftServerKit"],
        ),
    ],
)
