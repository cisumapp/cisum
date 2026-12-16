// swift-tools-version: 6.0

import PackageDescription

/// Song radio, the endless queue (`StationMixer`), with no UI: iOS runs it from Core and the
/// Android app through AndroidBridge.
let package = Package(
    name: "Radio",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "Radio", targets: ["Radio"]),
    ],
    dependencies: [
        .package(path: "../../Shared/Models"),
        .package(path: "../../Shared/Utilities"),
        .package(path: "../PlaybackCore"),
        .package(path: "../../../Packages/StreamingKit/YouTubeSDK"),
        .package(path: "../../../Packages/StreamingKit/SpotifySDK"),
    ],
    targets: [
        .target(
            name: "Radio",
            dependencies: [
                .product(name: "Models", package: "Models"),
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "PlaybackCore", package: "PlaybackCore"),
                .product(name: "YouTubeSDK", package: "YouTubeSDK"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
