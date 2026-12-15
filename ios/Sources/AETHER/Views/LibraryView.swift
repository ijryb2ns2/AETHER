// LibraryView.swift — AETHER (iOS)
// Searchable demo library with locally persisted favorites, and — with a YouTube Music
// session — YouTube Music search right in the same field. Tap plays and opens Now Playing.
// One column on iPhone, two on a wide iPad (AETHERCore.GridLayout.libraryColumns).
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct LibraryView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @State private var query = ""
    @State private var favoritesOnly = false
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 100

    private var visibleTracks: [Track] {
        FakeLibrary.tracks.filter { track in
            let matchesText = query.isEmpty || [track.title, track.artistLine, track.album?.title ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(query) }
            return matchesText && (!favoritesOnly || favorites.contains(track))
        }
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 500
            let contentWidth = Double(geo.size.width - Ink.edgePadding * 2)
            ZStack {
                Ink.black
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .center) {
                            Text("Library")
                                .font(AETHERFont.monument(compact ? 54 : 64))
                                .foregroundStyle(.white)
                            Spacer()
                            if showsSidebarToggle {
                                SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                            }
                        }
                        .padding(.top, compact ? 12 : 24)
                        Strapline(text: "\(visibleTracks.count) songs · \(favoritesOnly ? "favorites" : "demo library")")

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                searchField
                                favoritesFilter
                            }
                            .frame(minWidth: 440)
                            VStack(alignment: .leading, spacing: 10) {
                                searchField
                                favoritesFilter
                            }
                        }

                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            youtubeSearchResults
                        }

                        Group {
                            if visibleTracks.isEmpty {
                                ContentUnavailableView(
                                    favoritesOnly ? "No favorites yet" : "No results",
                                    systemImage: favoritesOnly ? "heart" : "magnifyingglass",
                                    description: Text(favoritesOnly ? "Tap a heart beside a song to save it here." : "Try another title, artist, or album.")
                                )
                                .foregroundStyle(Ink.grey)
                                .frame(maxWidth: .infinity, minHeight: 220)
                            } else {
                                LazyVGrid(columns: gridColumns(contentWidth: contentWidth), spacing: 8) {
                                    ForEach(visibleTracks) { track in
                                        trackRow(track)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, bottomClearance)
                    }
                    .padding(.horizontal, Ink.edgePadding)
                }
            }
        }
        .background(Ink.black)
        .task(id: query) {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, youtube.isConnected else {
                if term.isEmpty { await youtube.search("") }
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await youtube.search(term)
        }
    }

    @ViewBuilder
    private var youtubeSearchResults: some View {
        if youtube.isConnected || youtube.isSearching || youtube.searchError != nil {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("YOUTUBE MUSIC RESULTS").font(AETHERFont.label(10)).tracking(1.5).foregroundStyle(Ink.dim)
                    Spacer()
                    if youtube.isSearching { ProgressView().tint(.white).scaleEffect(0.8) }
                }
                if let message = youtube.searchError {
                    Text(message).font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                }
                ForEach(youtube.searchResults) { result in
                    Button {
                        onOpenNowPlaying()
                        Task { await player.playYouTube(result, queue: youtube.searchResults) }
                    } label: {
                        HStack(spacing: 11) {
                            AsyncImage(url: result.artworkURL) { image in image.resizable().scaledToFill() } placeholder: {
                                RoundedRectangle(cornerRadius: 7).fill(Ink.coal)
                                    .overlay(Image(systemName: "music.note").foregroundStyle(Ink.grey))
                            }
                            .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.title).font(AETHERFont.body(14)).foregroundStyle(.white).lineLimit(1)
                                Text(result.channelTitle).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.up.right.square").foregroundStyle(Ink.grey)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !youtube.playlists.isEmpty {
                            Menu("Add to playlist") {
                                ForEach(youtube.playlists) { playlist in
                                    Button(playlist.title) { Task { await youtube.add(result, to: playlist) } }
                                }
                            }
                        }
                    }
                }
                if youtube.canLoadMoreSearch {
                    Button {
                        Task { await youtube.searchMore() }
                    } label: {
                        Label("Load more", systemImage: "arrow.down.circle")
                            .font(AETHERFont.meta(12)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(youtube.isSearching)
                }
                if youtube.isConnected && youtube.searchResults.isEmpty && !youtube.isSearching && youtube.searchError == nil {
                    Text("No YouTube Music songs matched.")
                        .font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                }
            }
            .padding(14)
            .background(Ink.coal.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ink.grey)
            TextField("Search songs, artists, albums", text: $query)
                .font(AETHERFont.body(15))
                .foregroundStyle(.white)
                .tint(.white)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.grey)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Ink.coal, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.hairline, lineWidth: 1))
    }

    private var favoritesFilter: some View {
        Button { favoritesOnly.toggle() } label: {
            Label("Favorites", systemImage: favoritesOnly ? "heart.fill" : "heart")
                .font(AETHERFont.label(11))
                .foregroundStyle(favoritesOnly ? Ink.signal : .white)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Ink.coal, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(favoritesOnly ? "Show all songs" : "Show favorite songs")
    }

    private func trackRow(_ track: Track) -> some View {
        HStack(spacing: 4) {
            Button {
                player.play(track: track)
                onOpenNowPlaying()
            } label: {
                HStack(spacing: 12) {
                    cover(asset: track.artwork.url(px: 200) ?? "statue-hera")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(AETHERFont.body(15))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artistLine)
                            .font(AETHERFont.meta(12))
                            .foregroundStyle(Ink.grey)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(timeString(track.durationMs))
                        .font(AETHERFont.micro(9))
                        .foregroundStyle(Ink.dim)
                    if player.currentTrack.id == track.id && player.isPlaying {
                        Image(systemName: "waveform")
                            .foregroundStyle(Ink.signal)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the player")

            Button { favorites.toggle(track) } label: {
                Image(systemName: favorites.contains(track) ? "heart.fill" : "heart")
                    .font(.system(size: 16))
                    .foregroundStyle(favorites.contains(track) ? Ink.signal : Ink.grey)
                    .frame(width: 40, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorites.contains(track) ? "Remove from favorites" : "Add to favorites")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(player.currentTrack.id == track.id ? Ink.coal : .clear,
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private func cover(asset: String) -> some View {
        Group {
            if let img = UIImage(named: asset) {
                Image(uiImage: img).resizable().scaledToFill()
            } else { Ink.coal }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func gridColumns(contentWidth: Double) -> [GridItem] {
        let n = GridLayout.libraryColumns(width: contentWidth)
        return Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, n))
    }

    private func timeString(_ ms: Int64?) -> String {
        guard let ms else { return "--:--" }
        let s = Int(ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
