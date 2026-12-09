// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Aesthetics",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "Aesthetics", targets: ["Aesthetics"]),
    ],
    dependencies: [
        .package(path: "../Utilities"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", .upToNextMajor(from: "8.9.0")),
    ],
    targets: [
        .target(
            name: "Aesthetics",
            dependencies: [
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "Kingfisher", package: "Kingfisher"),
                .target(name: "LiquidGlassKit", condition: .when(platforms: [.iOS])),
            ],
            swiftSettings: [
                // Private-API glass tier (CABackdropLayer / CAFilter), on in every configuration
                // by the owner's decision. Remove this line to build without it.
                .define("CISUM_PRIVATE_GLASS"),
                // LiquidGlassKit as the iOS 17-18 glass engine (see CisumLiquidGlassKitView.swift).
                .define("CISUM_LIQUIDGLASSKIT", .when(platforms: [.iOS])),
            ]
        ),
        // Local fork of DnV1eX/LiquidGlassKit, trial only and unlicensed upstream: see Sources/LiquidGlassKit/FORK.md.
        .target(name: "LiquidGlassKit", path: "Sources/LiquidGlassKit", exclude: ["FORK.md"]),
        .testTarget(
            name: "AestheticsTests",
            dependencies: ["Aesthetics"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
