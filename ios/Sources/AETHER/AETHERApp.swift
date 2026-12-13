// AETHERApp.swift — AETHER (iOS)
// GPL-3.0 — AETHER (GHOSTxASR/AETHER). Account metadata is opt-in; audio remains demo-only.

import SwiftUI

@main
struct AETHERApp: App {
    @StateObject private var player = FakePlayer()
    @StateObject private var youtubeAccount = YouTubeMusicAccount()
    @StateObject private var favorites = FavoriteTracks()

    init() {
        AETHERFont.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(player)
                .environmentObject(youtubeAccount)
                .environmentObject(favorites)
                .preferredColorScheme(.dark)
        }
    }
}
