// LibraryView.swift — AETHER (iOS)
// The listener's library: their songs and favorites on this phone, and — with a YouTube Music
// session — the account's own shelves (playlists, albums, artists, liked songs), plus YouTube
// Music search with the service's filters and its suggestions, right in the same field.
// One column on iPhone, two on a wide iPad (AETHERCore.GridLayout.libraryColumns).
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @EnvironmentObject private var router: MusicRouter
    @ObservedObject private var device = DeviceLibrary.shared

    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var shelf: Shelf = .songs
    @State private var showImporter = false
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 100

    /// The shelves this page shows: this phone's songs, then the account's own.
    enum Shelf: String, CaseIterable, Identifiable {
        case songs = "Songs"
        case downloads = "Downloads"
        case onPhone = "On phone"
        case liked = "Liked"
        case albums = "Albums"
        case artists = "Artists"
        case playlists = "Playlists"
        case history = "History"

        var id: String { rawValue }

        var numbered: YouTubeMusicAccount.LibraryShelf? {
            switch self {
            case .songs, .downloads, .onPhone: return nil
            case .liked: return .liked
            case .albums: return .albums
            case .artists: return .artists
            case .playlists: return .playlists
            case .history: return .history
            }
        }
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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
                        Strapline(text: subtitle)

                        searchField
                        shelfChips

                        if isSearching {
                            searchArea(compact: compact)
                        } else {
                            shelfContent(compact: compact, contentWidth: contentWidth)
                        }
                        Color.clear.frame(height: bottomClearance)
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
            await youtube.suggest(term)
            await youtube.search(term, scope: youtube.searchScope)
        }
        .task(id: shelf) {
            guard let numbered = shelf.numbered else { return }
            await youtube.loadLibrary(numbered)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task { await device.importFiles(urls) }
            case .failure(let error):
                print("import failed: \(error.localizedDescription)")
            }
        }
    }

    private var subtitle: String {
        if isSearching { return "YouTube Music search" }
        switch shelf {
        case .songs: return "\(visibleTracks.count) songs · \(favoritesOnly ? "favorites" : "this phone")"
        case .downloads: return "\(device.kept.count) kept for offline"
        case .onPhone: return "\(device.imported.count) files you brought"
        case .history: return "\(youtube.history.count) songs played"
        case .liked: return "\(youtube.likedSongs.count) liked songs"
        case .albums: return "\(youtube.libraryAlbums.count) albums"
        case .artists: return "\(youtube.libraryArtists.count) artists"
        case .playlists: return "\(youtube.playlists.count) playlists"
        }
    }

    // MARK: Search field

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

    // MARK: The shelf switcher

    private var shelfChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if isSearching {
                    ForEach(YouTubeMusicAccount.SearchScope.allCases) { scope in
                        chip(scope.rawValue, on: youtube.searchScope == scope) {
                            Task { await youtube.search(query, scope: scope) }
                        }
                    }
                } else {
                    ForEach(Shelf.allCases) { item in
                        chip(item.rawValue, on: shelf == item) {
                            shelf = item
                            if item == .songs { favoritesOnly = false }
                        }
                    }
                    if shelf == .songs {
                        chip("Favorites", on: favoritesOnly, icon: favoritesOnly ? "heart.fill" : "heart") {
                            favoritesOnly.toggle()
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, on: Bool, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 11)) }
                Text(title.uppercased()).font(AETHERFont.label(10)).tracking(1.2)
            }
            .foregroundStyle(on ? Ink.black : .white)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(on ? .white : Ink.coal, in: Capsule())
            .overlay(Capsule().stroke(on ? .clear : Ink.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
    }

    // MARK: What the shelf holds

    @ViewBuilder
    private func shelfContent(compact: Bool, contentWidth: Double) -> some View {
        switch shelf {
        case .songs:
            songs(contentWidth: contentWidth)
        case .downloads, .onPhone:
            deviceSongs
        case .liked:
            videoShelf(youtube.likedSongs, playAll: true)
        case .history:
            videoShelf(youtube.history, playAll: true)
        case .albums, .artists:
            shelfGrid(compact: compact, contentWidth: contentWidth)
        case .playlists:
            playlistRows
        }
    }

    @ViewBuilder
    private func songs(contentWidth: Double) -> some View {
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

    @ViewBuilder
    private func videoShelf(_ videos: [YouTubePlaylistVideo], playAll: Bool) -> some View {
        let shelfName: YouTubeMusicAccount.LibraryShelf? = shelf.numbered
        if !youtube.isConnected {
            signInPrompt("Sign in to see what YouTube Music holds for you.")
        } else if videos.isEmpty {
            placeholder(youtube.loadingShelf == shelfName ? "Loading…" : "Nothing here yet.")
        } else {
            LazyVStack(spacing: 2) {
                if playAll {
                    HStack(spacing: 10) {
                        Button {
                            guard let first = videos.first else { return }
                            onOpenNowPlaying()
                            Task { await player.playYouTube(first, queue: videos) }
                        } label: {
                            Label("Play all", systemImage: "play.fill")
                                .font(AETHERFont.label(10)).tracking(1.2)
                                .foregroundStyle(Ink.black)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Button { startRadio(videos[0]) } label: {
                            Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                                .font(AETHERFont.label(10)).tracking(1.2)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(Ink.coal, in: Capsule())
                                .overlay(Capsule().stroke(Ink.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.bottom, 8)
                }
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    PageTrackRow(
                        index: index + 1,
                        video: video,
                        isCurrent: player.currentTrack.id.key == video.id,
                        isFavorite: favorites.contains(video.playableTrack),
                        onPlay: {
                            onOpenNowPlaying()
                            Task { await player.playYouTube(video, queue: videos) }
                        },
                        onFavorite: { favorites.toggle(video.playableTrack) })
                    .contextMenu {
                        Button { player.playNext(video.playableTrack) } label: {
                            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button { player.addToQueue(video.playableTrack) } label: {
                            Label("Add to queue", systemImage: "text.append")
                        }
                        Button { startRadio(video) } label: {
                            Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                        }
                        Button { Task { await device.keep(video.playableTrack) } } label: {
                            Label(device.fileURL(for: video.playableTrack.id.value) == nil
                                  ? "Keep offline" : "Kept on this phone", systemImage: "arrow.down.circle")
                        }
                    }
                }
            }
        }
    }

    // MARK: What is on the phone (Android's Downloads and OnThisPhone)

    @ViewBuilder
    private var deviceSongs: some View {
        let songs = shelf == .downloads ? device.kept : device.imported
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let message = device.message {
                    Text(message).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(2)
                }
                Spacer(minLength: 6)
                if shelf == .onPhone {
                    Button { showImporter = true } label: {
                        Label("Import files", systemImage: "square.and.arrow.down")
                            .font(AETHERFont.label(10)).tracking(1.2)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(Ink.coal, in: Capsule())
                            .overlay(Capsule().stroke(Ink.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            if songs.isEmpty {
                placeholder(shelf == .downloads
                            ? "Nothing kept yet. A song's menu has Keep offline."
                            : "No files brought in yet. Import files picks them from the phone.")
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        let video = YouTubePlaylistVideo(track: device.track(for: song))
                        PageTrackRow(
                            index: index + 1,
                            video: video,
                            isCurrent: player.currentTrack.id == video.playableTrack.id,
                            isFavorite: favorites.contains(video.playableTrack),
                            onPlay: { playDevice(song) },
                            onFavorite: { favorites.toggle(video.playableTrack) })
                        .contextMenu {
                            Button { player.playNext(video.playableTrack) } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button { player.addToQueue(video.playableTrack) } label: {
                                Label("Add to queue", systemImage: "text.append")
                            }
                            Button(role: .destructive) { device.remove(song) } label: {
                                Label(song.isImport ? "Remove from the phone" : "Take off the phone",
                                      systemImage: "trash")
                            }
                        }
                    }
                }
                if shelf == .onPhone {
                    Button { showImporter = true } label: {
                        Label("Import more files", systemImage: "plus")
                            .font(AETHERFont.meta(12)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
            }
        }
    }

    private func playDevice(_ song: DeviceLibrary.Song) {
        let songs = shelf == .downloads ? device.kept : device.imported
        let queue = songs.map { device.track(for: $0) }
        guard let index = queue.firstIndex(where: { $0.id.value == song.id }) else { return }
        onOpenNowPlaying()
        player.play(queue: queue, startAt: index, openStreams: true)
    }

    @ViewBuilder
    private func shelfGrid(compact: Bool, contentWidth: Double) -> some View {
        let items = shelf == .albums ? youtube.libraryAlbums : youtube.libraryArtists
        if !youtube.isConnected {
            signInPrompt("Sign in to see the albums and artists you saved in YouTube Music.")
        } else if items.isEmpty {
            placeholder(youtube.loadingShelf == shelf.numbered ? "Loading…" : "Nothing saved here yet.")
        } else {
            LazyVGrid(columns: gridColumns(contentWidth: contentWidth), spacing: 16) {
                ForEach(items) { item in
                    ShelfTile(item: item, width: compact ? 150 : 168) {
                        if let collection = item.collection, let page = MusicPage(collection) {
                            router.open(page)
                        } else {
                            Task { await playCollection(item) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playlistRows: some View {
        if !youtube.isConnected {
            signInPrompt("Sign in to see your YouTube Music playlists.")
        } else if youtube.playlists.isEmpty {
            placeholder(youtube.loadingShelf == .playlists ? "Loading playlists…" : "No playlists yet.")
        } else {
            LazyVStack(spacing: 8) {
                ForEach(youtube.playlists) { playlist in
                    Button { router.open(.playlist(id: playlist.id)) } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: playlist.artworkURL) { $0.resizable().scaledToFill() } placeholder: {
                                RoundedRectangle(cornerRadius: 8).fill(Ink.coal)
                                    .overlay(Image(systemName: "music.note.list").foregroundStyle(Ink.grey))
                            }
                            .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(playlist.title).font(AETHERFont.body(15)).foregroundStyle(.white).lineLimit(1)
                                Text("\(playlist.itemCount ?? 0) videos · \(playlist.subtitle)")
                                    .font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Ink.dim)
                        }
                        .padding(8)
                        .contentShape(Rectangle())
                        .background(Ink.coal.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Search results

    @ViewBuilder
    private func searchArea(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !youtube.suggestions.isEmpty && youtube.searchResults.isEmpty && !youtube.isSearching {
                suggestionList
            }
            collectionsFound
            songsFound
        }
    }

    @ViewBuilder
    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 2) {
            Strapline(text: "Suggested")
            ForEach(youtube.suggestions, id: \.self) { suggestion in
                Button { query = suggestion } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Ink.dim)
                        Text(suggestion).font(AETHERFont.body(14)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var collectionsFound: some View {
        if !youtube.searchCollections.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Strapline(text: "Albums, artists and playlists")
                ForEach(youtube.searchCollections) { item in
                    Button {
                        if let collection = item.collection, let page = MusicPage(collection) {
                            router.open(page)
                        } else {
                            Task { await playCollection(item) }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: item.artworkURL) { $0.resizable().scaledToFill() } placeholder: {
                                RoundedRectangle(cornerRadius: 7).fill(Ink.coal)
                                    .overlay(Image(systemName: "square.stack").foregroundStyle(Ink.dim))
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: isArtist(item) ? 24 : 7))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(AETHERFont.body(14)).foregroundStyle(.white).lineLimit(1)
                                Text(item.subtitle).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Ink.dim)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(Ink.coal.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private var songsFound: some View {
        if youtube.isConnected || youtube.isSearching || youtube.searchError != nil {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Strapline(text: "YouTube Music results")
                    Spacer()
                    if youtube.isSearching { ProgressView().tint(.white).scaleEffect(0.8) }
                }
                if let message = youtube.searchError {
                    Text(message).font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                }
                ForEach(youtube.searchResults) { result in
                    Button {
                        onOpenNowPlaying()
                        let queue = youtube.searchResults
                        Task { await player.playYouTube(result, queue: queue) }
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
                        Button { player.playNext(result.playableTrack) } label: {
                            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button { player.addToQueue(result.playableTrack) } label: {
                            Label("Add to queue", systemImage: "text.append")
                        }
                        Button {
                            Task { await youtube.setLiked(true, for: result) }
                        } label: {
                            Label("Like in YouTube Music", systemImage: "hand.thumbsup")
                        }
                        Button { startRadio(result) } label: {
                            Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                        }
                        Button { Task { await device.keep(result.playableTrack) } } label: {
                            Label(device.fileURL(for: result.playableTrack.id.value) == nil
                                  ? "Keep offline" : "Kept on this phone", systemImage: "arrow.down.circle")
                        }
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

    // MARK: Rows and states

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

    @ViewBuilder
    private func signInPrompt(_ text: String) -> some View {
        Text(text)
            .font(AETHERFont.meta(12))
            .foregroundStyle(Ink.grey)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.coal.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(AETHERFont.meta(12))
            .foregroundStyle(Ink.grey)
            .frame(maxWidth: .infinity, minHeight: 160)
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

    /// A song's own radio, from the song the listener pointed at.
    private func startRadio(_ video: YouTubePlaylistVideo) {
        Task {
            let queue = await youtube.radio(for: video)
            guard let first = queue.first else { return }
            onOpenNowPlaying()
            await player.playYouTube(first, queue: queue)
        }
    }

    private func timeString(_ ms: Int64?) -> String {
        guard let ms else { return "--:--" }
        let s = Int(ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// An artist's picture is round; an album's or a playlist's is square.
    private func isArtist(_ item: YouTubeMusicHomeItem) -> Bool {
        if case .artist = item.collection { return true }
        return false
    }

    private func playCollection(_ item: YouTubeMusicHomeItem) async {
        let videos = await youtube.fetchVideos(for: item)
        guard let first = videos.first else { return }
        onOpenNowPlaying()
        await player.playYouTube(first, queue: videos)
    }
}
