// HomeView.swift — AETHER (iOS) — "Listen"
// Fake-data home: halftone statue backdrop, fake sections. One layout for
// iPhone and iPad, decided by available width (AETHERCore.GridLayout).
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @EnvironmentObject private var router: MusicRouter
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 100

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 500
            let contentWidth = Double(geo.size.width - Ink.edgePadding * 2)
            ZStack {
                StatuePrint(asset: "statue-hera")
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 22 : 28) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Listen")
                                    .font(AETHERFont.monument(compact ? 54 : 64))
                                    .foregroundStyle(.white)
                                ElegantClock()
                            }
                            Spacer()
                            if showsSidebarToggle {
                                SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                            }
                        }
                        .padding(.top, compact ? 12 : 24)
                        Strapline(text: youtube.isConnected ? "Your YouTube Music" : "A music sanctuary")
                        if youtube.isConnected {
                            accountHome(compact: compact)
                        } else {
                            demoSections(compact: compact, contentWidth: contentWidth)
                        }
                        Strapline(text: youtube.isConnected ? "Tap a result to continue in YouTube Music" : "Sign in to load your personal YouTube Music home")
                            .padding(.bottom, bottomClearance)
                    }
                    .padding(.horizontal, Ink.edgePadding)
                }
            }
        }
        .background(Ink.black)
        .task {
            if youtube.isConnected && youtube.homeShelves.isEmpty && !youtube.isLoadingHome {
                await youtube.refreshHome()
            }
        }
    }

    // MARK: - The signed-in listener's YouTube Music home

    @ViewBuilder
    private func accountHome(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Your mix, recent listening, and recommendations")
                    .font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                Spacer(minLength: 8)
                Button { Task { await youtube.refreshHome() } } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.white).padding(8)
                }
                .buttonStyle(.plain).disabled(youtube.isLoadingHome)
                .accessibilityLabel("Refresh YouTube Music home")
            }
            if youtube.isLoadingHome && youtube.homeShelves.isEmpty {
                ProgressView("Loading your home…").tint(.white).frame(maxWidth: .infinity, minHeight: 180)
            } else if let error = youtube.homeError {
                VStack(alignment: .leading, spacing: 10) {
                    Text(error).font(AETHERFont.meta(13)).foregroundStyle(Ink.grey)
                    Button("Try again") { Task { await youtube.refreshHome() } }.tint(.white)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            } else if youtube.homeShelves.isEmpty {
                Text("YouTube Music did not return any home shelves.")
                    .font(AETHERFont.meta(13)).foregroundStyle(Ink.grey)
            } else {
                ForEach(youtube.homeShelves) { shelf in
                    section(title: shelf.title) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(shelf.items) { item in
                                    Button { open(item, from: shelf) } label: {
                                        VStack(alignment: .leading, spacing: 7) {
                                            AsyncImage(url: item.artworkURL) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                RoundedRectangle(cornerRadius: 12).fill(Ink.coal)
                                                    .overlay(Image(systemName: item.kind == .video ? "music.note" : "square.stack").foregroundStyle(Ink.grey))
                                            }
                                            .frame(width: compact ? 128 : 142, height: compact ? 128 : 142)
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                            Text(item.title).font(AETHERFont.titleSmall(11)).foregroundStyle(.white).lineLimit(2)
                                            Text(item.subtitle).font(AETHERFont.meta(10)).foregroundStyle(Ink.grey).lineLimit(1)
                                        }
                                        .frame(width: compact ? 128 : 142, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if item.kind == .collection {
                                            Button {
                                                Task { await play(item, from: shelf) }
                                            } label: {
                                                Label("Play all", systemImage: "play.fill")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// A shelf tile: a song plays with the shelf's other songs as Up Next; an album, playlist or
    /// artist opens its own page (long-press still plays a collection straight through).
    private func open(_ item: YouTubeMusicHomeItem, from shelf: YouTubeMusicHomeShelf) {
        if item.kind == .collection, let collection = item.collection, let page = MusicPage(collection) {
            router.open(page)
            return
        }
        Task { await play(item, from: shelf) }
    }

    /// A shelf tile: a song plays with the shelf's other songs as Up Next; a collection opens
    /// into its songs and plays from the first.
    private func play(_ item: YouTubeMusicHomeItem, from shelf: YouTubeMusicHomeShelf) async {
        if item.kind == .video {
            let queue = shelf.items.filter { $0.kind == .video }.map { $0.video }
            onOpenNowPlaying()
            await player.playYouTube(item.video, queue: queue)
        } else {
            let videos = await youtube.fetchVideos(for: item)
            guard let first = videos.first else { return }
            onOpenNowPlaying()
            await player.playYouTube(first, queue: videos)
        }
    }

    // MARK: - Demo catalogue (no session)

    @ViewBuilder
    private func demoSections(compact: Bool, contentWidth: Double) -> some View {
        section(title: "Quick picks") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(FakeLibrary.tracks.prefix(6)) { track in
                        Button { player.play(track: track); onOpenNowPlaying() } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                cover(asset: track.artwork.url(px: 600) ?? "statue-hera", size: compact ? 128 : 140)
                                Text(track.title.uppercased())
                                    .font(AETHERFont.titleSmall(11))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.artistLine)
                                    .font(AETHERFont.meta(12))
                                    .foregroundStyle(Ink.grey)
                                    .lineLimit(1)
                            }
                            .frame(width: compact ? 128 : 140, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        section(title: "Albums") {
            LazyVGrid(columns: gridColumns(contentWidth: contentWidth), spacing: 16) {
                ForEach(FakeLibrary.albums) { album in
                    VStack(alignment: .leading, spacing: 8) {
                        gridCover(asset: album.asset)
                        Text(album.title.uppercased())
                            .font(AETHERFont.titleSmall(11))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(album.artist)
                            .font(AETHERFont.meta(12))
                            .foregroundStyle(Ink.grey)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func section(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(AETHERFont.display(24))
                .foregroundStyle(.white)
            content()
        }
    }

    private func cover(asset: String, size: CGFloat) -> some View {
        Group {
            if let img = UIImage(named: asset) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Ink.coal
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline, lineWidth: 1))
    }

    /// Album cover that fills whatever column width the grid gives it (square,
    /// as a cover is), so 2 columns on iPhone and 3–4 on iPad both look whole.
    private func gridCover(asset: String) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = UIImage(named: asset) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Ink.coal
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline, lineWidth: 1))
    }

    private func gridColumns(contentWidth: Double) -> [GridItem] {
        let n = GridLayout.albumColumns(width: contentWidth)
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: max(1, n))
    }
}
