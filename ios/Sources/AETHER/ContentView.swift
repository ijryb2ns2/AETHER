// ContentView.swift — AETHER (iOS)
// Root shell, adaptive by AVAILABLE WIDTH (AETHERCore.ShellLayout):
//   • iPhone / narrow iPad windows (compact): bottom glass tab bar + mini player,
//     no sidebar — the phone's rooms, after the Android tab bar (Shell.kt).
//   • Full-size iPad (regular): NavigationSplitView sidebar + detail, with the
//     sidebar toggle in each page's own header (unchanged behaviour).
// Now Playing is a full-screen cover and the mini player sits at the foot.
// GPL-3.0 — AETHER.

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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Which album, playlist or artist page is open over the room below.
    @StateObject private var router = MusicRouter()
    @State private var selection: RootTab? = .listen
    @State private var showNowPlaying = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// Chosen by available width, never by device model (ShellLayout).
    private var compact: Bool {
        ShellLayout.chrome(compactWidth: horizontalSizeClass == .compact) == .bottomTabBar
    }
    private var sidebarExpanded: Bool { columnVisibility == .all }
    private func toggleSidebar() {
        withAnimation(.snappy(duration: 0.28)) {
            columnVisibility = sidebarExpanded ? .detailOnly : .all
        }
    }

    var body: some View {
        Group {
            if compact {
                compactShell
            } else {
                splitShell
            }
        }
        .background(Ink.black.ignoresSafeArea())
        .tint(.white)
        .task { await youtube.restoreSession() }
        // iPad hides the status strip and reaches the top edge (as it did before).
        // iPhone keeps its top safe area (nothing under the sensor housing) and
        // the system's clock/battery in the black strip above the content.
        .statusBarHidden(!compact)
        .ignoresSafeArea(.container, edges: compact ? Edge.Set() : Edge.Set.top)
        .environmentObject(router)
        .overlay {
            if router.isOpen {
                MusicPageView(onOpenNowPlaying: { showNowPlaying = true })
                    .environmentObject(router)
                    .environmentObject(player)
                    .environmentObject(favorites)
                    .environmentObject(youtube)
            }
        }
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView(onClose: { showNowPlaying = false })
                .environmentObject(player)
                .environmentObject(favorites)
                .environmentObject(youtube)
                .statusBarHidden(true)
        }
    }

    // MARK: - Regular width: iPad sidebar + detail (unchanged)

    private var splitShell: some View {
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
                detailContent(compact: false)
                VStack {
                    Spacer()
                    MiniPlayerView(onTap: { showNowPlaying = true })
                }
            }
            .background(Ink.black)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Compact width: iPhone bottom glass tab bar

    private var compactShell: some View {
        ZStack {
            detailContent(compact: true)
            VStack(spacing: 0) {
                Spacer()
                MiniPlayerView(onTap: { showNowPlaying = true }, bottomPadding: 6)
                bottomTabBar
            }
        }
        .background(Ink.black)
    }

    /// The rooms at the foot of the screen: the same one-glass capsule as the
    /// iPad sidebar's content, in the Android tab bar's arrangement (mark over
    /// the name in spaced capitals), with a spring on the selection.
    private var bottomTabBar: some View {
        HStack(spacing: 0) {
            ForEach(RootTab.allCases, id: \.self) { tab in
                let selected = (selection ?? .listen) == tab
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        selection = tab
                        columnVisibility = .detailOnly
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: .regular))
                        Text(tab.title.uppercased())
                            .font(AETHERFont.label(8))
                            .tracking(1.2)
                    }
                    .foregroundStyle(selected ? .white : Ink.grey)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
            }
        }
        .glass(cornerRadius: 28)
        .padding(.horizontal, Ink.edgePadding)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: - Shared detail content

    @ViewBuilder
    private func detailContent(compact: Bool) -> some View {
        let clearance: CGFloat = compact ? 172 : 100
        let toggleVisible = !compact
        switch selection ?? .listen {
        case .library:
            LibraryView(onOpenNowPlaying: { showNowPlaying = true },
                        sidebarExpanded: sidebarExpanded,
                        onToggleSidebar: toggleSidebar,
                        showsSidebarToggle: toggleVisible,
                        bottomClearance: clearance)
        case .settings:
            SettingsView(sidebarExpanded: sidebarExpanded,
                         onToggleSidebar: toggleSidebar,
                         onOpenNowPlaying: { showNowPlaying = true },
                         showsSidebarToggle: toggleVisible,
                         bottomClearance: compact ? 172 : 100)
        case .about:
            LicenseView(sidebarExpanded: sidebarExpanded,
                        onToggleSidebar: toggleSidebar,
                        showsSidebarToggle: toggleVisible,
                        bottomClearance: compact ? 150 : 40)
        case .listen:
            HomeView(onOpenNowPlaying: { showNowPlaying = true },
                     sidebarExpanded: sidebarExpanded,
                     onToggleSidebar: toggleSidebar,
                     showsSidebarToggle: toggleVisible,
                     bottomClearance: clearance)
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
