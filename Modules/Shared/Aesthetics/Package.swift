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
                // Private-API glass tier (CABackdropLayer / CAFilter), on in every configuration
                // by the owner's decision. Remove this line to build without it.
                .define("CISUM_PRIVATE_GLASS"),
            ]
        ),
        .testTarget(
            name: "AestheticsTests",
            dependencies: ["Aesthetics"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
