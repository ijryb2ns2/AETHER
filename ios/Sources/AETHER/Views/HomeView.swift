// HomeView.swift — AETHER (iOS) — "Listen"
// Fake-data home: halftone statue backdrop, fake sections. GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            ZStack {
                StatuePrint(asset: "statue-hera")
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Listen")
                                    .font(AETHERFont.monument(64))
                                    .foregroundStyle(.white)
                                ElegantClock()
                            }
                            Spacer()
                            SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                        }
                        .padding(.top, 24)
                        Strapline(text: youtube.isConnected ? "Your YouTube Music" : "A music sanctuary")
                        if youtube.isConnected {
                            accountHome
                        } else {
                            demoSections(width: geo.size.width)
                        }
                        Strapline(text: youtube.isConnected ? "Tap a result to continue in YouTube Music" : "Demo catalogue")
                            .padding(.bottom, 100)
                    }
                    .padding(.horizontal, Ink.edgePadding)
                }
            }
        }
        .background(Ink.black)
        .task { if youtube.isConnected && youtube.homeShelves.isEmpty { await youtube.refreshHome() } }
    }

    @ViewBuilder
    private var accountHome: some View {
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
                                    Button { Task { await play(item, from: shelf) } } label: {
                                        VStack(alignment: .leading, spacing: 7) {
                                            AsyncImage(url: item.artworkURL) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                RoundedRectangle(cornerRadius: 12).fill(Ink.coal)
                                                    .overlay(Image(systemName: item.kind == .video ? "music.note" : "square.stack").foregroundStyle(Ink.grey))
                                            }
                                            .frame(width: 142, height: 142)
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                            Text(item.title).font(AETHERFont.titleSmall(11)).foregroundStyle(.white).lineLimit(2)
                                            Text(item.subtitle).font(AETHERFont.meta(10)).foregroundStyle(Ink.grey).lineLimit(1)
                                        }
                                        .frame(width: 142, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func play(_ item: YouTubeMusicHomeItem, from shelf: YouTubeMusicHomeShelf) async {
        let queue = shelf.items.filter { $0.kind == .video }.map {
            YouTubePlaylistVideo(id: $0.id, title: $0.title, channelTitle: $0.subtitle, artworkURL: $0.artworkURL)
        }
        if item.kind == .video {
            let selected = YouTubePlaylistVideo(id: item.id, title: item.title, channelTitle: item.subtitle, artworkURL: item.artworkURL)
            await player.playYouTube(selected, queue: queue)
            onOpenNowPlaying()
        } else {
            let videos = await youtube.fetchVideos(for: item)
            guard let first = videos.first else { return }
            await player.playYouTube(first, queue: videos)
            onOpenNowPlaying()
        }
    }

    @ViewBuilder
    private func demoSections(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            section(title: "Quick picks") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(FakeLibrary.tracks.prefix(6)) { track in
                            Button { player.play(track: track); onOpenNowPlaying() } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    cover(asset: track.artwork.url(px: 600) ?? "statue-hera", size: 140)
                                    Text(track.title.uppercased()).font(AETHERFont.titleSmall(11)).foregroundStyle(.white).lineLimit(1)
                                    Text(track.artistLine).font(AETHERFont.meta(12)).foregroundStyle(Ink.grey).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            section(title: "Albums") {
                LazyVGrid(columns: gridColumns(width: width), spacing: 16) {
                    ForEach(FakeLibrary.albums) { album in
                        VStack(alignment: .leading, spacing: 8) {
                            cover(asset: album.asset, size: 160)
                            Text(album.title.uppercased()).font(AETHERFont.titleSmall(11)).foregroundStyle(.white)
                            Text(album.artist).font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                        }
                    }
                }
            }
            Text("Sign in to load your personal YouTube Music home.")
                .font(AETHERFont.meta(12)).foregroundStyle(Ink.dim)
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

    private func gridColumns(width: CGFloat) -> [GridItem] {
        let n = GridLayout.columns(width: Double(width))
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: max(1, n))
    }
}
