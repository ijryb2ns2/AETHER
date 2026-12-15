// swift-tools-version: 5.9
// Package.swift — AETHERCore (SwiftPM, for `swift test` on macOS/Linux)
// The iOS app itself is built with Xcode (AETHER-iOS.xcodeproj) for IPA export.
// This package covers ONLY the pure-logic core so tests can run without Xcode.
// GPL-3.0 — AETHER (GHOSTxASR/AETHER).

import PackageDescription

let package = Package(
    name: "AETHERCore",
    // macOS is declared because `swift test` builds for the host: without it SwiftPM falls back
    // to its default macOS deployment target (10.13), where CryptoKit (10.15) and the async
    // URLSession API (12.0) do not exist, so the core would not compile on the CI runner.
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "AETHERCore", targets: ["AETHERCore"])
    ],
    targets: [
        .target(name: "AETHERCore", path: "Sources/AETHERCore",
                resources: [.copy("Resources/eq_headphones.json")]),
        .testTarget(name: "AETHERCoreTests", dependencies: ["AETHERCore"], path: "Tests/AETHERCoreTests",
                    resources: [.copy("Fixtures")])
    ]
)
