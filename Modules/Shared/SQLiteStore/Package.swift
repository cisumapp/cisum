// swift-tools-version: 6.0

import PackageDescription

/// cisum's stores on Android, where there is no SwiftData: the same protocols as the Apple
/// stores (`Models/Persistence`), kept in a bundled SQLite (the NDK exposes none to apps).
let package = Package(
    name: "SQLiteStore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SQLiteStore", targets: ["SQLiteStore"]),
    ],
    dependencies: [
        .package(path: "../Models"),
        .package(url: "https://github.com/swiftlang/swift-toolchain-sqlite", from: "1.0.9"),
    ],
    targets: [
        .target(
            name: "SQLiteStore",
            dependencies: [
                .product(name: "Models", package: "Models"),
                .product(name: "SwiftToolchainCSQLite", package: "swift-toolchain-sqlite"),
            ]
        ),
        .testTarget(name: "SQLiteStoreTests", dependencies: ["SQLiteStore"]),
    ],
    swiftLanguageModes: [.v6]
)
