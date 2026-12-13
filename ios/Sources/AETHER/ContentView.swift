// ContentView.swift — AETHER (iOS)
// Root: iPad NavigationSplitView (sidebar + detail) with Now Playing as a
// full-screen cover and a mini player at the foot. GPL-3.0 — AETHER.

import SwiftUI

enum RootTab: String, Hashable, CaseIterable {
    case listen, library, settings, about
    var title: String {
        switch self {
        case .listen: return "Listen"
        case .library: return "Library"
        case .settings: return "Settings"
        case .about: return "About"
        }
    }
    var icon: String {
        switch self {
        case .listen: return "waveform"
        case .library: return "music.note.list"
        case .settings: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @State private var selection: RootTab? = .listen
    @State private var showNowPlaying = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var sidebarExpanded: Bool { columnVisibility == .all }
    private func toggleSidebar() {
        withAnimation(.snappy(duration: 0.28)) {
            columnVisibility = sidebarExpanded ? .detailOnly : .all
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(RootTab.allCases, id: \.self, selection: $selection) { tab in
                Label(tab.title, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(Ink.black)
            .foregroundStyle(.white)
            .toolbar(.hidden, for: .navigationBar)
        } detail: {
            ZStack {
                if selection == .library {
                    LibraryView(onOpenNowPlaying: { showNowPlaying = true },
                                sidebarExpanded: sidebarExpanded,
                                onToggleSidebar: toggleSidebar)
                } else if selection == .settings {
                    SettingsView(sidebarExpanded: sidebarExpanded,
                                 onToggleSidebar: toggleSidebar,
                                 onOpenNowPlaying: { showNowPlaying = true })
                } else if selection == .about {
                    LicenseView(sidebarExpanded: sidebarExpanded,
                                onToggleSidebar: toggleSidebar)
                } else {
                    HomeView(onOpenNowPlaying: { showNowPlaying = true },
                             sidebarExpanded: sidebarExpanded,
                             onToggleSidebar: toggleSidebar)
                }
                VStack {
                    Spacer()
                    MiniPlayerView(onTap: { showNowPlaying = true })
                }
            }
            .background(Ink.black)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(.white)
        .task { await youtube.restoreSession() }
        // Hide the iPad status strip and let the black/halftone canvas reach the top edge.
        .statusBarHidden(true)
        .ignoresSafeArea(.container, edges: .top)
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView(onClose: { showNowPlaying = false })
                .environmentObject(player)
                .environmentObject(favorites)
                .statusBarHidden(true)
        }
    }
}

/// An in-content sidebar control, so NavigationSplitView does not reserve a
/// separate empty navigation-bar strip above the listening/library screen.
struct SidebarToggleButton: View {
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: expanded ? "sidebar.left" : "sidebar.right")
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Collapse sidebar" : "Expand sidebar")
    }
}
