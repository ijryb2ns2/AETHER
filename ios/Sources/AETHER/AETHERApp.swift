// AETHERApp.swift — AETHER (iOS)
// GPL-3.0 — AETHER (GHOSTxASR/AETHER). Demo library plus optional YouTube Music account
// (opt-in sign-in; demo tracks stay silent, YouTube Music tracks play real audio).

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
