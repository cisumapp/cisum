// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Rechords",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "Rechords",
            targets: ["Rechords"]
        ),
    ],
    dependencies: [
        .package(path: "../../Shared/Models"),
        .package(path: "../../Shared/Utilities"),
        .package(path: "../../../Packages/StreamingKit/AirbudsKit"),
        .package(path: "../../../Packages/StreamingKit/SpotifySDK"),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "Rechords",
            dependencies: [
                .product(name: "Models", package: "Models"),
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "AirbudsKit", package: "AirbudsKit"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
            ],
            resources: [
                .copy("Resources"),
            ]
        ),
        .testTarget(
            name: "RechordsTests",
            dependencies: ["Rechords", .product(name: "Models", package: "Models")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
