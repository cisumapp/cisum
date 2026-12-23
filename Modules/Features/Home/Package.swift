// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Home",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "Home",
            targets: ["Home"]
        ),
        // The view model alone, without SwiftUI: the Android app runs it through AndroidBridge.
        .library(
            name: "HomeCore",
            targets: ["HomeCore"]
        ),
    ],
    dependencies: [
        .package(path: "../../Shared/Aesthetics"),
        .package(path: "../../Shared/Utilities"),
        .package(path: "../../Shared/Models"),
        .package(path: "../../Shared/Catalog"),
        .package(path: "../Albums"),
        .package(path: "../Library"),
        .package(path: "../Playlists"),
        .package(path: "../Tracks"),
        .package(path: "../PlaybackCore"),
        .package(path: "../Player"),
        .package(path: "../Rechords"),
        .package(path: "../../../Packages/StreamingKit/YouTubeSDK"),
        .package(path: "../../../Packages/StreamingKit/SpotifySDK"),
    ],
    targets: [
        .target(
            name: "HomeCore",
            dependencies: [
                .product(name: "Models", package: "Models"),
                .product(name: "PlaybackCore", package: "PlaybackCore"),
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "YouTubeSDK", package: "YouTubeSDK"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
            ]
        ),
        .target(
            name: "Home",
            dependencies: [
                "HomeCore",
                .product(name: "Aesthetics", package: "Aesthetics"),
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "Models", package: "Models"),
                .product(name: "Catalog", package: "Catalog"),
                .product(name: "Albums", package: "Albums"),
                .product(name: "Library", package: "Library"),
                .product(name: "Playlists", package: "Playlists"),
                .product(name: "Tracks", package: "Tracks"),
                .product(name: "Player", package: "Player"),
                .product(name: "Rechords", package: "Rechords"),
                .product(name: "YouTubeSDK", package: "YouTubeSDK"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
