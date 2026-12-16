// CollectionPageView.swift — AETHER (iOS)
// An album's or a playlist's own page: its art and length, Play and Shuffle, then
// every song in the service's order. Tapping a song plays from there with the rest
// of the page as Up Next; the menu adds a song to a playlist, and a playlist of the
// listener's own can take one out again.
// GPL-3.0 — AETHER.

import SwiftUI

struct CollectionPageView: View {
    let page: MusicPage
    var onOpenNowPlaying: () -> Void = {}

    @EnvironmentObject private var router: MusicRouter
    @EnvironmentObject private var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @ObservedObject private var device = DeviceLibrary.shared

    @State private var collection: YouTubeCollectionPage?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var showsFullDescription = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 700
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 18 : 26) {
                    PageHeaderBar(kind: page.kindLabel) { router.back() }

                    if let collection {
                        header(collection, compact: compact)
                        actions(collection)
                        songs(collection)
                    } else if isLoading {
                        loading
                    } else {
                        failure
                    }
                }
                .padding(.horizontal, Ink.edgePadding)
                .padding(.top, 12)
                .padding(.bottom, 56)
                .frame(maxWidth: 900, alignment: .leading)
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
        let result: MusicPageResult<YouTubeCollectionPage>
        switch page {
        case .album(let id):
            result = await youtube.albumPage(browseId: id)
        case .playlist(let id):
            result = await youtube.playlistPage(id: id)
        case .artist:
            result = .failed("That page is not a collection.")
        }
        collection = result.value
        errorMessage = result.message
        isLoading = false
    }

    private func loadMore(_ token: PageToken) async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        let result = await youtube.moreTracks(after: token)
        if let more = result.value, var current = collection {
            current.tracks.append(contentsOf: more.tracks)
            current.next = more.next
            collection = current
        } else if let message = result.message {
            errorMessage = message
        }
        isLoadingMore = false
    }

    // MARK: Header

    @ViewBuilder
    private func header(_ collection: YouTubeCollectionPage, compact: Bool) -> some View {
        let side: CGFloat = compact ? 126 : 208
        HStack(alignment: .bottom, spacing: compact ? 16 : 24) {
            AsyncImage(url: collection.artworkURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 14).fill(Ink.coal)
                    .overlay(Image(systemName: collection.kind == .album ? "square.stack" : "music.note.list")
                        .font(.system(size: 26))
                        .foregroundStyle(Ink.dim))
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.hairline, lineWidth: 1))

            VStack(alignment: .leading, spacing: 7) {
                Text(collection.title)
                    .font(AETHERFont.display(compact ? 25 : 34))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(collection.subtitle)
                    .font(AETHERFont.meta(compact ? 12 : 13))
                    .foregroundStyle(Ink.grey)
                    .lineLimit(2)
                if let details = collection.details {
                    Text(details.uppercased())
                        .font(AETHERFont.label(9))
                        .tracking(1.3)
                        .foregroundStyle(Ink.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let description = collection.description, !description.isEmpty {
                    Text(description)
                        .font(AETHERFont.meta(11))
                        .foregroundStyle(Ink.dim)
                        .lineLimit(showsFullDescription ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    Button(showsFullDescription ? "Less" : "More") {
                        withAnimation(.snappy(duration: 0.2)) { showsFullDescription.toggle() }
                    }
                    .font(AETHERFont.label(9))
                    .tracking(1.2)
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ collection: YouTubeCollectionPage) -> some View {
        HStack(spacing: 10) {
            PageActionButton(title: "Play", icon: "play.fill", prominent: true) {
                start(collection.tracks, at: 0)
            }
            .disabled(collection.tracks.isEmpty)
            PageActionButton(title: "Shuffle", icon: "shuffle") {
                start(collection.tracks.shuffled(), at: 0)
            }
            .disabled(collection.tracks.count < 2)
            Spacer(minLength: 0)
            if let message = errorMessage {
                Text(message)
                    .font(AETHERFont.meta(10))
                    .foregroundStyle(Ink.signal)
                    .lineLimit(2)
                    .frame(maxWidth: 240, alignment: .trailing)
            }
        }
        .opacity(collection.tracks.isEmpty ? 0.5 : 1)
    }

    // MARK: Songs

    @ViewBuilder
    private func songs(_ collection: YouTubeCollectionPage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PageSectionTitle(text: collection.kind == .album ? "Songs" : "Playlist")
            if collection.tracks.isEmpty {
                Text(isLoading ? "Loading songs…" : "The service did not send any songs here.")
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.grey)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(collection.tracks.enumerated()), id: \.element.id) { index, video in
                        PageTrackRow(
                            index: index + 1,
                            video: video,
                            isCurrent: player.currentTrack.id == video.playableTrack.id,
                            isFavorite: favorites.contains(video.playableTrack),
                            onPlay: { start(collection.tracks, at: index) },
                            onFavorite: { favorites.toggle(video.playableTrack) })
                        .contextMenu {
                            Button {
                                start(collection.tracks, at: index)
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
                            if collection.editable, video.playlistEntryID != nil {
                                Button(role: .destructive) {
                                    Task { await remove(video, from: collection) }
                                } label: {
                                    Label("Remove from this playlist", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                if let next = collection.next {
                    Button {
                        Task { await loadMore(next) }
                    } label: {
                        HStack(spacing: 7) {
                            if isLoadingMore {
                                ProgressView().tint(.white).scaleEffect(0.7)
                            } else {
                                Image(systemName: "arrow.down.circle").font(.system(size: 13))
                            }
                            Text(isLoadingMore ? "Loading…" : "Load more songs")
                                .font(AETHERFont.label(10)).tracking(1.2)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Ink.coal.opacity(0.6), in: Capsule())
                        .overlay(Capsule().stroke(Ink.edge, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingMore)
                    .padding(.top, 8)
                }
            }
        }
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
            Text(errorMessage ?? "This page did not load.")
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

    /// A song's own radio: the service's list round it, starting with the song itself.
    private func startRadio(_ video: YouTubePlaylistVideo) {
        Task {
            let queue = await youtube.radio(for: video)
            guard let first = queue.first else { return }
            onOpenNowPlaying()
            await player.playYouTube(first, queue: queue)
        }
    }

    // MARK: Playing

    private func start(_ tracks: [YouTubePlaylistVideo], at index: Int) {
        guard tracks.indices.contains(index) else { return }
        onOpenNowPlaying()
        let queue = tracks
        let video = tracks[index]
        Task { await player.playYouTube(video, queue: queue) }
    }

    private func remove(_ video: YouTubePlaylistVideo, from collection: YouTubeCollectionPage) async {
        let playlist = YouTubePlaylist(id: collection.id, title: collection.title,
                                       subtitle: collection.subtitle,
                                       itemCount: collection.tracks.count,
                                       artworkURL: collection.artworkURL)
        await youtube.remove(video, from: playlist)
        await load()
    }
}
