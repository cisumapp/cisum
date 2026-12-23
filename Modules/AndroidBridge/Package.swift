// swift-tools-version: 6.3

import PackageDescription

/// cisum's Swift core for the Android app (`libCisumBridge.so`).
///
/// `BridgeCore` is plain Swift: each call takes strings and returns a JSON string. It runs the
/// StreamingKit SDKs and the app's own modules (PlaybackCore, Models), the same code iOS runs.
/// `CisumBridge` is the JNI shell the Kotlin app loads. `cisum-probe` makes the same calls from
/// `adb shell`, without the app. Lived in StreamingKit until it needed the app's modules.
let package = Package(
    name: "AndroidBridge",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CisumBridge", type: .dynamic, targets: ["CisumBridge"]),
        .executable(name: "cisum-probe", targets: ["cisum-probe"]),
    ],
    dependencies: [
        .package(path: "../../Packages/StreamingKit/YouTubeSDK"),
        .package(path: "../../Packages/StreamingKit/iTunesKit"),
        .package(path: "../../Packages/StreamingKit/LyricsKit"),
        .package(path: "../../Packages/StreamingKit/SpotifySDK"),
        .package(path: "../../Packages/StreamingKit/ProviderSDK"),
        .package(path: "../Features/PlaybackCore"),
        .package(path: "../Shared/Models"),
        .package(path: "../Features/Home"),
        .package(path: "../Features/Radio"),
        .package(path: "../Shared/SQLiteStore"),
        .package(path: "../Shared/Catalog"),
        .package(path: "../Shared/SearchCore"),
        .package(url: "https://github.com/swiftlang/swift-java-jni-core", from: "0.5.1"),
    ],
    targets: [
        .target(
            name: "BridgeCore",
            dependencies: [
                .product(name: "YouTubeSDK", package: "YouTubeSDK"),
                .product(name: "iTunesKit", package: "iTunesKit"),
                .product(name: "LyricsKit", package: "LyricsKit"),
                .product(name: "SpotifySDK", package: "SpotifySDK"),
                .product(name: "ProviderSDK", package: "ProviderSDK"),
                .product(name: "PlaybackCore", package: "PlaybackCore"),
                .product(name: "Models", package: "Models"),
                .product(name: "HomeCore", package: "Home"),
                .product(name: "Radio", package: "Radio"),
                .product(name: "SQLiteStore", package: "SQLiteStore"),
                .product(name: "Catalog", package: "Catalog"),
                .product(name: "SearchCore", package: "SearchCore"),
            ],
            // Static FoundationNetworking pulls in libcurl, but SwiftPM's autolink list leaves out
            // curl's own deps, so --static-swift-stdlib links fail with undefined BIO_*/SSL_*.
            linkerSettings: ["ssl", "crypto", "z"].map { .linkedLibrary($0, .when(platforms: [.android])) }
        ),
        .systemLibrary(name: "CAndroidLooper"),
        .target(
            name: "CisumBridge",
            dependencies: [
                "BridgeCore",
                .product(name: "SwiftJavaJNICore", package: "swift-java-jni-core"),
                .target(name: "CAndroidLooper", condition: .when(platforms: [.android])),
            ]
        ),
        .executableTarget(name: "cisum-probe", dependencies: ["BridgeCore"]),
        // Here because Home's own package has UI, which `swift test` cannot build (Kingfisher).
        .testTarget(
            name: "HomeCoreTests",
            dependencies: [
                .product(name: "HomeCore", package: "Home"),
                .product(name: "Models", package: "Models"),
                .product(name: "PlaybackCore", package: "PlaybackCore"),
            ]
        ),
    ]
)
