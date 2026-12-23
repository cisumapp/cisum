// swift-tools-version: 6.3

import PackageDescription

/// Search's business logic with no UI or storage: fetching every service, turning results into
/// `FederatedSearchItem`s and ranking them. Builds for Apple platforms and Android.
let package = Package(
    name: "SearchCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "SearchCore", targets: ["SearchCore"]),
    ],
    dependencies: [
        .package(path: "../Models"),
        .package(path: "../Utilities"),
        .package(path: "../../Features/PlaybackCore"),
        .package(path: "../../../Packages/StreamingKit/YouTubeSDK"),
        .package(path: "../../../Packages/StreamingKit/iTunesKit"),
        .package(path: "../../../Packages/StreamingKit/SpotifySDK"),
    ],
    targets: [
        .target(
            name: "SearchCore",
            dependencies: [
                .product(name: "Models", package: "Models"),
                .product(name: "Utilities", package: "Utilities"),
                .product(name: "PlaybackCore", package: "PlaybackCore"),
                .product(name: "YouTubeSDK", package: "YouTubeSDK"),
                .product(name: "iTunesKit", package: "iTunesKit"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
            ]
        ),
        .testTarget(name: "SearchCoreTests", dependencies: ["SearchCore"]),
    ],
    swiftLanguageModes: [.v6]
)
