// AETHERApp.swift — AETHER (iOS)
// GPL-3.0 — AETHER (GHOSTxASR/AETHER). Fake-data UI stage: no audio, no network.

import SwiftUI

@main
struct AETHERApp: App {
    @StateObject private var player = FakePlayer()

    init() {
        AETHERFont.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(player)
                .preferredColorScheme(.dark)
        }
    }
}
