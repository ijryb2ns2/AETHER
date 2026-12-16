// ArtistPageView.swift — AETHER (iOS)
// An artist's own page: their face, how many listen, their top songs, and every
// shelf the service sent — Albums, Singles & EPs, Videos, Featured on, Fans might
// also like. A tile opens the album or playlist it stands for.
// GPL-3.0 — AETHER.

import SwiftUI

struct ArtistPageView: View {
    let browseId: String
    var onOpenNowPlaying: () -> Void = {}

    @EnvironmentObject private var router: MusicRouter
    @EnvironmentObject private var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @ObservedObject private var device = DeviceLibrary.shared

    @State private var artist: YouTubeArtistDetail?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var showsFullDescription = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 700
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 20 : 28) {
                    PageHeaderBar(kind: "Artist") { router.back() }

                    if let artist {
                        header(artist, compact: compact)
                        actions(artist)
                        topSongs(artist)
                        ForEach(artist.shelves) { shelf in
                            shelfRow(shelf, compact: compact)
                        }
                    } else if isLoading {
                        loading
                    } else {
                        failure
                    }
                }
                .padding(.horizontal, Ink.edgePadding)
                .padding(.top, 12)
                .padding(.bottom, 56)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
        }
        .background(Ink.black.ignoresSafeArea())
        .task { await load() }
    }

    // MARK: Loading

    private func load() async {
        isLoading = true
        errorMessage = nil
        let result = await youtube.artistPage(browseId: browseId)
        artist = result.value
        errorMessage = result.message
        isLoading = false
    }

    // MARK: Header

    @ViewBuilder
    private func header(_ artist: YouTubeArtistDetail, compact: Bool) -> some View {
        let side: CGFloat = compact ? 110 : 168
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: compact ? 16 : 22) {
                AsyncImage(url: artist.artworkURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Circle().fill(Ink.coal)
                        .overlay(Image(systemName: "music.mic").font(.system(size: 24)).foregroundStyle(Ink.dim))
                }
                .frame(width: side, height: side)
                .clipShape(Circle())
                .overlay(Circle().stroke(Ink.hairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 6) {
                    Text(artist.name)
                        .font(AETHERFont.display(compact ? 26 : 36))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle = artist.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(AETHERFont.meta(compact ? 12 : 13))
                            .foregroundStyle(Ink.grey)
                            .lineLimit(2)
                    }
                    if let subscribers = artist.subscribers, !subscribers.isEmpty {
                        Text(subscribers.uppercased())
                            .font(AETHERFont.label(9))
                            .tracking(1.3)
                            .foregroundStyle(Ink.dim)
                    }
                }
                Spacer(minLength: 0)
            }

            if let description = artist.description, !description.isEmpty {
                Text(description)
                    .font(AETHERFont.meta(11))
                    .foregroundStyle(Ink.dim)
                    .lineLimit(showsFullDescription ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                Button(showsFullDescription ? "Less" : "More") {
                    withAnimation(.snappy(duration: 0.2)) { showsFullDescription.toggle() }
                }
                .font(AETHERFont.label(9))
                .tracking(1.2)
                .foregroundStyle(.white)
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func actions(_ artist: YouTubeArtistDetail) -> some View {
        HStack(spacing: 10) {
            PageActionButton(title: "Play", icon: "play.fill", prominent: true) {
                start(artist.topTracks, at: 0)
            }
            .disabled(artist.topTracks.isEmpty)
            PageActionButton(title: "Shuffle", icon: "shuffle") {
                start(artist.topTracks.shuffled(), at: 0)
            }
            .disabled(artist.topTracks.count < 2)
            Spacer(minLength: 0)
            if let message = errorMessage {
                Text(message)
                    .font(AETHERFont.meta(10))
                    .foregroundStyle(Ink.signal)
                    .lineLimit(2)
                    .frame(maxWidth: 240, alignment: .trailing)
            }
        }
    }

    // MARK: Top songs

    @ViewBuilder
    private func topSongs(_ artist: YouTubeArtistDetail) -> some View {
        if !artist.topTracks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                PageSectionTitle(text: "Top songs")
                VStack(spacing: 2) {
                    ForEach(Array(artist.topTracks.enumerated()), id: \.element.id) { index, video in
                        PageTrackRow(
                            index: index + 1,
                            video: video,
                            isCurrent: player.currentTrack.id == video.playableTrack.id,
                            isFavorite: favorites.contains(video.playableTrack),
                            onPlay: { start(artist.topTracks, at: index) },
                            onFavorite: { favorites.toggle(video.playableTrack) })
                        .contextMenu {
                            Button {
                                start(artist.topTracks, at: index)
                            } label: {
                                Label("Play from here", systemImage: "play.fill")
                            }
                            Button { player.playNext(video.playableTrack) } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button { player.addToQueue(video.playableTrack) } label: {
                                Label("Add to queue", systemImage: "text.append")
                            }
                            Button {
                                Task { await youtube.setLiked(true, for: video) }
                            } label: {
                                Label("Like in YouTube Music", systemImage: "hand.thumbsup")
                            }
                            Button { startRadio(video) } label: {
                                Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                            }
                            Button { Task { await device.keep(video.playableTrack) } } label: {
                                Label(device.fileURL(for: video.playableTrack.id.value) == nil
                                      ? "Keep offline" : "Kept on this phone", systemImage: "arrow.down.circle")
                            }
                            if !youtube.playlists.isEmpty {
                                Menu {
                                    ForEach(youtube.playlists) { playlist in
                                        Button(playlist.title) {
                                            Task { await youtube.add(video, to: playlist) }
                                        }
                                    }
                                } label: {
                                    Label("Add to playlist", systemImage: "text.badge.plus")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: The service's shelves

    @ViewBuilder
    private func shelfRow(_ shelf: YouTubeMusicHomeShelf, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PageSectionTitle(text: shelf.title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shelf.items) { item in
                        ShelfTile(item: item, width: compact ? 118 : 136) {
                            open(item, from: shelf)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// A song's own radio: the service's list round it, starting with the song itself.
    private func startRadio(_ video: YouTubePlaylistVideo) {
        Task {
            let queue = await youtube.radio(for: video)
            guard let first = queue.first else { return }
            onOpenNowPlaying()
            await player.playYouTube(first, queue: queue)
        }
    }

    // MARK: Playing and opening

    private func open(_ item: YouTubeMusicHomeItem, from shelf: YouTubeMusicHomeShelf) {
        if item.kind == .collection, let collection = item.collection, let page = MusicPage(collection) {
            router.open(page)
        } else {
            let videos = shelf.items.filter { $0.kind == .video }.map(\.video)
            let queue = videos.isEmpty ? [item.video] : videos
            guard let index = queue.firstIndex(where: { $0.id == item.id }) else { return }
            start(queue, at: index)
        }
    }

    private func start(_ tracks: [YouTubePlaylistVideo], at index: Int) {
        guard tracks.indices.contains(index) else { return }
        onOpenNowPlaying()
        let queue = tracks
        let video = tracks[index]
        Task { await player.playYouTube(video, queue: queue) }
    }

    // MARK: States

    private var loading: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView().tint(.white)
            Text("Opening…")
                .font(AETHERFont.meta(12))
                .foregroundStyle(Ink.grey)
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .center)
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(errorMessage ?? "This artist did not load.")
                .font(AETHERFont.meta(13))
                .foregroundStyle(Ink.grey)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Try again") { Task { await load() } }
                    .font(AETHERFont.meta(12))
                    .tint(.white)
                Button("Back") { router.back() }
                    .font(AETHERFont.meta(12))
                    .tint(.white)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
    }
}
