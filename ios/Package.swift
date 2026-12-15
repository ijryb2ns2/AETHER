// swift-tools-version: 5.9
// Package.swift — AETHERCore (SwiftPM, for `swift test` on macOS/Linux)
// The iOS app itself is built with Xcode (AETHER-iOS.xcodeproj) for IPA export.
// This package covers ONLY the pure-logic core so tests can run without Xcode.
// GPL-3.0 — AETHER (GHOSTxASR/AETHER).

import PackageDescription

let package = Package(
    name: "AETHERCore",
    platforms: [.iOS(.v17)],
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
