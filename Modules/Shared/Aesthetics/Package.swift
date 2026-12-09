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
            ],
            swiftSettings: [
                // Private-API glass tier (CABackdropLayer / CAFilter). Debug builds only; release
                // builds contain none of it. See CisumBackdropGlassView.swift.
                .define("CISUM_PRIVATE_GLASS", .when(configuration: .debug)),
            ]
        ),
        .testTarget(
            name: "AestheticsTests",
            dependencies: ["Aesthetics"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
