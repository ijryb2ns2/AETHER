// ContentView.swift — AETHER (iOS)
// Root: iPad NavigationSplitView (sidebar + detail) with Now Playing as a
// full-screen cover and a mini player at the foot. GPL-3.0 — AETHER.

import SwiftUI

enum RootTab: String, Hashable, CaseIterable {
    case listen, library, about
    var title: String {
        switch self {
        case .listen: return "Listen"
        case .library: return "Library"
        case .about: return "About"
        }
    }
    var icon: String {
        switch self {
        case .listen: return "waveform"
        case .library: return "music.note.list"
        case .about: return "info.circle"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var player: FakePlayer
    @State private var selection: RootTab? = .listen
    @State private var showNowPlaying = false

    var body: some View {
        NavigationSplitView {
            List(RootTab.allCases, id: \.self, selection: $selection) { tab in
                Label(tab.title, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(Ink.black)
            .foregroundStyle(.white)
            .navigationTitle("AETHER")
        } detail: {
            ZStack {
                if selection == .library {
                    LibraryView(onOpenNowPlaying: { showNowPlaying = true })
                } else if selection == .about {
                    LicenseView()
                } else {
                    HomeView(onOpenNowPlaying: { showNowPlaying = true })
                }
                VStack {
                    Spacer()
                    MiniPlayerView(onTap: { showNowPlaying = true })
                }
            }
            .background(Ink.black)
        }
        .tint(.white)
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView(onClose: { showNowPlaying = false })
                .environmentObject(player)
        }
    }
}
