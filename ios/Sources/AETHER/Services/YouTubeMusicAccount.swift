// YouTubeMusicAccount.swift — the signed-in YouTube Music account, over AETHERCore's
// YouTubeMusic facade (WEB_REMIX requests with the Keychain-backed website session).
// The Android app's own account/catalogue path; not a public Google OAuth API.
// GPL-3.0 — AETHER.

import Combine
import Foundation

/// One row of a list: the thin shape the views draw, backed by the core's `Track` when known.
struct YouTubePlaylistVideo: Identifiable, Hashable {
    let id: String
    let title: String
    let channelTitle: String
    let artworkURL: URL?
    let playlistEntryID: String?
    let track: Track?
    let context: PlayContext?

    init(id: String, title: String, channelTitle: String, artworkURL: URL?,
         playlistEntryID: String? = nil, track: Track? = nil, context: PlayContext? = nil) {
        self.id = id
        self.title = title
        self.channelTitle = channelTitle
        self.artworkURL = artworkURL
        self.playlistEntryID = playlistEntryID
        self.track = track
        self.context = context
    }

    init(track: Track) {
        self.id = track.id.key
        self.title = track.title
        self.channelTitle = track.artistLine
        self.artworkURL = Self.url(track.artwork)
        self.playlistEntryID = track.entryId
        self.track = track
        self.context = track.context
    }

    static func url(_ artwork: Artwork) -> URL? {
        guard let raw = artwork.url(px: 544) else { return nil }
        return URL(string: raw)
    }

    /// The core `Track` for playback: the source's own when there is one, else a plain song.
    var playableTrack: Track {
        if let track { return track }
        return Track(id: .of(source: YTSource.source, key: id), title: title,
                     artists: channelTitle.isEmpty ? [] : [ArtistRef(name: channelTitle)],
                     artwork: artworkURL.map { Artwork.single(url: $0.absoluteString, width: 544, height: 544) } ?? .none,
                     context: context)
    }
}

struct YouTubePlaylist: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let itemCount: Int?
    let artworkURL: URL?
}

struct YouTubeMusicHomeItem: Identifiable, Hashable {
    enum Kind: Hashable { case video, collection }
    let id: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let kind: Kind
    /// What the item is, when it is a collection the catalogue can open.
    let collection: Collection?
    /// The song itself, for a `.video` item (its service context, length and entry id).
    let track: Track?

    enum Collection: Hashable {
        case album(String)
        case artist(String)
        case playlist(String)
        case podcast(String)
    }

    init(id: String, title: String, subtitle: String, artworkURL: URL?, kind: Kind,
         collection: Collection? = nil, track: Track? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.kind = kind
        self.collection = collection
        self.track = track
    }

    /// The row a shelf's item plays as (a `.video` item, or any item as a single song).
    var video: YouTubePlaylistVideo {
        if let track { return YouTubePlaylistVideo(track: track) }
        return YouTubePlaylistVideo(id: id, title: title, channelTitle: subtitle, artworkURL: artworkURL)
    }
}

struct YouTubeMusicHomeShelf: Identifiable, Hashable {
    let id: String
    let title: String
    let items: [YouTubeMusicHomeItem]
}

@MainActor
final class YouTubeMusicAccount: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var playlists: [YouTubePlaylist] = []
    @Published private(set) var selectedPlaylistID: String?
    @Published private(set) var videosByPlaylist: [String: [YouTubePlaylistVideo]] = [:]
    @Published private(set) var loadingPlaylistIDs: Set<String> = []
    @Published private(set) var playlistErrors: [String: String] = [:]
    @Published private(set) var searchResults: [YouTubePlaylistVideo] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchError: String?
    @Published private(set) var homeShelves: [YouTubeMusicHomeShelf] = []
    @Published private(set) var isLoadingHome = false
    @Published private(set) var homeError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let store = YouTubeMusicSessionStore()
    let client: YouTubeMusic
    private var lastSearchQuery = ""
    private var lastSearchFilter: YTSearchFilter?
    private var lastSearchNext: PageToken?
    @Published private(set) var canLoadMoreSearch = false

    init() {
        let region: @Sendable () -> String = {
            let code = Locale.current.region?.identifier ?? "US"
            return code.isEmpty ? "US" : code
        }
        let language: @Sendable () -> String = {
            let code = Locale.current.language.languageCode?.identifier ?? "en"
            return code.isEmpty ? "en" : code
        }
        client = YouTubeMusic(language: language, region: region,
                              session: { YouTubeMusicSessionStore().load() })
    }

    // MARK: Session

    /// Pick up a session saved earlier. A second call (another tab appearing) is a no-op:
    /// the refresh buttons and sign-in are what reload.
    func restoreSession() async {
        guard store.load() != nil else { return }
        guard !isConnected else { return }
        isConnected = true
        await refreshPlaylists()
        await refreshHome()
    }

    func signIn(cookieHeader: String) async {
        guard YouTubeMusicWebSession.parse(cookieHeader) != nil else {
            errorMessage = "YouTube Music sign-in did not return a usable session. Please try again."
            return
        }
        store.save(cookieHeader: cookieHeader)
        isConnected = true
        errorMessage = nil
        await refreshPlaylists()
        await refreshHome()
    }

    func disconnect() {
        store.delete()
        isConnected = false
        playlists = []
        selectedPlaylistID = nil
        videosByPlaylist = [:]
        loadingPlaylistIDs = []
        playlistErrors = [:]
        searchResults = []
        searchError = nil
        canLoadMoreSearch = false
        homeShelves = []
        homeError = nil
        errorMessage = nil
    }

    /// A call that says the session has ended signs the listener out.
    @discardableResult
    private func note(_ error: YTError) -> Bool {
        if error == .authExpired || error == .authRequired {
            disconnect()
            return true
        }
        return false
    }

    // MARK: Searching

    func search(_ query: String) async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else {
            searchResults = []
            searchError = nil
            canLoadMoreSearch = false
            return
        }
        isSearching = true
        searchError = nil
        defer { isSearching = false }
        lastSearchQuery = term
        lastSearchFilter = nil
        let result = await client.search(query: term)
        switch result {
        case .success(let results):
            lastSearchNext = results.next
            canLoadMoreSearch = results.next != nil
            searchResults = Self.videos(from: results.items)
        case .failure(let error):
            note(error)
            searchError = error.userMessage
            searchResults = []
            canLoadMoreSearch = false
        }
    }

    func searchMore() async {
        guard let next = lastSearchNext, let token = YTMapping.continuation(next), !lastSearchQuery.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        let result = await client.searchMore(query: lastSearchQuery, filter: lastSearchFilter, continuation: token)
        switch result {
        case .success(let page):
            lastSearchNext = page.next
            canLoadMoreSearch = page.next != nil
            let seen = Set(searchResults.map { $0.id })
            let more = Self.videos(from: page.items).filter { !seen.contains($0.id) }
            searchResults.append(contentsOf: more)
        case .failure(let error):
            note(error)
            searchError = error.userMessage
        }
    }

    // MARK: Home

    func refreshHome() async {
        isLoadingHome = true
        homeError = nil
        defer { isLoadingHome = false }
        var sections: [FeedSection] = []
        let first = await client.home()
        switch first {
        case .success(let feed):
            sections = feed.sections
            var next = feed.next
            var pages = 0
            while pages < 4, let token = next, let continuation = YTMapping.continuation(token) {
                let more = await client.homeMore(continuation: continuation)
                guard case .success(let rest) = more else { break }
                sections.append(contentsOf: rest.sections)
                next = rest.next
                pages += 1
            }
        case .failure(let error):
            note(error)
            homeError = error.userMessage
            return
        }
        homeShelves = sections.enumerated().compactMap { index, section in
            let items = section.items.compactMap(Self.homeItem)
            guard !items.isEmpty else { return nil }
            return YouTubeMusicHomeShelf(id: "shelf-\(index)-\(section.title)", title: section.title, items: items)
        }
    }

    private static func homeItem(_ entity: MediaEntity) -> YouTubeMusicHomeItem? {
        switch entity {
        case .track(let track):
            return YouTubeMusicHomeItem(id: track.id.key, title: track.title,
                                        subtitle: track.artistLine.isEmpty ? (track.album?.title ?? "YouTube Music") : track.artistLine,
                                        artworkURL: YouTubePlaylistVideo.url(track.artwork), kind: .video,
                                        collection: nil, track: track)
        case .album(let album):
            return YouTubeMusicHomeItem(id: album.id.key, title: album.title,
                                        subtitle: album.subtitle ?? (album.artistLine.isEmpty ? "Album" : album.artistLine),
                                        artworkURL: YouTubePlaylistVideo.url(album.artwork), kind: .collection,
                                        collection: .album(album.id.key))
        case .artist(let artist):
            return YouTubeMusicHomeItem(id: artist.id.key, title: artist.name,
                                        subtitle: artist.subtitle ?? "Artist",
                                        artworkURL: YouTubePlaylistVideo.url(artist.artwork), kind: .collection,
                                        collection: .artist(artist.id.key))
        case .playlist(let playlist):
            return YouTubeMusicHomeItem(id: playlist.id.key, title: playlist.title,
                                        subtitle: playlist.subtitle ?? (playlist.author ?? "Playlist"),
                                        artworkURL: YouTubePlaylistVideo.url(playlist.artwork), kind: .collection,
                                        collection: .playlist(playlist.id.key))
        case .podcast(let podcast):
            return YouTubeMusicHomeItem(id: podcast.id.key, title: podcast.title,
                                        subtitle: podcast.subtitle ?? (podcast.author ?? "Podcast"),
                                        artworkURL: YouTubePlaylistVideo.url(podcast.artwork), kind: .collection,
                                        collection: .podcast(podcast.id.key))
        case .link:
            return nil
        }
    }

    // MARK: Library playlists

    func refreshPlaylists() async {
        guard store.load() != nil else {
            isConnected = false
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        var items: [MediaEntity] = []
        let first = await client.library(browseId: YouTubeMusic.libraryPlaylists)
        switch first {
        case .success(let page):
            items = page.items
            var next = page.next
            var pages = 0
            while pages < 20, let token = next, let continuation = YTMapping.continuation(token) {
                let more = await client.libraryMore(continuation: continuation)
                guard case .success(let rest) = more else { break }
                items.append(contentsOf: rest.items)
                next = rest.next
                pages += 1
            }
        case .failure(let error):
            note(error)
            errorMessage = error.userMessage
            return
        }
        var seen = Set<String>()
        playlists = items.compactMap { entity -> YouTubePlaylist? in
            guard case .playlist(let p) = entity, seen.insert(p.id.key).inserted else { return nil }
            return YouTubePlaylist(id: p.id.key, title: p.title,
                                   subtitle: p.subtitle ?? (p.author ?? "YouTube Music playlist"),
                                   itemCount: p.trackCount,
                                   artworkURL: YouTubePlaylistVideo.url(p.artwork))
        }
        videosByPlaylist = [:]
        playlistErrors = [:]
        selectedPlaylistID = nil
        isConnected = true
    }

    func createPlaylist(title: String) async {
        guard store.load() != nil else { errorMessage = "Sign in to manage playlists."; return }
        let result = await client.createPlaylist(title: title, description: nil, videoIds: [])
        switch result {
        case .success:
            await refreshPlaylists()
        case .failure(let error):
            note(error)
            errorMessage = error.userMessage
        }
    }

    func renamePlaylist(_ playlist: YouTubePlaylist, title: String) async {
        guard store.load() != nil else { return }
        let result = await client.renamePlaylist(playlistId: playlist.id, title: title)
        switch result {
        case .success: await refreshPlaylists()
        case .failure(let error): note(error); errorMessage = error.userMessage
        }
    }

    func deletePlaylist(_ playlist: YouTubePlaylist) async {
        guard store.load() != nil else { return }
        let result = await client.deletePlaylist(playlistId: playlist.id)
        switch result {
        case .success: await refreshPlaylists()
        case .failure(let error): note(error); errorMessage = error.userMessage
        }
    }

    func add(_ video: YouTubePlaylistVideo, to playlist: YouTubePlaylist) async {
        guard store.load() != nil else { return }
        let result = await client.addToPlaylist(playlistId: playlist.id, videoIds: [video.id])
        switch result {
        case .success:
            videosByPlaylist[playlist.id] = nil
            if selectedPlaylistID == playlist.id { await loadPlaylist(playlist) }
        case .failure(let error):
            note(error)
            errorMessage = error.userMessage
        }
    }

    func remove(_ video: YouTubePlaylistVideo, from playlist: YouTubePlaylist) async {
        guard store.load() != nil, let entry = video.playlistEntryID else { return }
        let result = await client.removeFromPlaylist(playlistId: playlist.id, entries: [(video.id, entry)])
        switch result {
        case .success:
            videosByPlaylist[playlist.id] = nil
            if selectedPlaylistID == playlist.id { await loadPlaylist(playlist) }
        case .failure(let error):
            note(error)
            errorMessage = error.userMessage
        }
    }

    func togglePlaylist(_ playlist: YouTubePlaylist) async {
        if selectedPlaylistID == playlist.id {
            selectedPlaylistID = nil
        } else {
            selectedPlaylistID = playlist.id
            await loadPlaylist(playlist)
        }
    }

    func loadPlaylist(_ playlist: YouTubePlaylist) async {
        guard videosByPlaylist[playlist.id] == nil,
              !loadingPlaylistIDs.contains(playlist.id),
              store.load() != nil else { return }
        loadingPlaylistIDs.insert(playlist.id)
        playlistErrors[playlist.id] = nil
        defer { loadingPlaylistIDs.remove(playlist.id) }
        let result = await client.playlistTracks(playlistId: playlist.id)
        switch result {
        case .success(let page):
            videosByPlaylist[playlist.id] = page.tracks.map(YouTubePlaylistVideo.init(track:))
        case .failure(let error):
            note(error)
            playlistErrors[playlist.id] = error.userMessage
        }
    }

    /// The songs of a home collection (album, artist's top songs, playlist, podcast) in order.
    func fetchVideos(for item: YouTubeMusicHomeItem) async -> [YouTubePlaylistVideo] {
        guard let collection = item.collection else { return [] }
        let tracks: [Track]
        switch collection {
        case .podcast:
            return []
        case .playlist(let id):
            let result = await client.playlistTracks(playlistId: id)
            guard case .success(let page) = result else {
                if case .failure(let error) = result { note(error); errorMessage = error.userMessage }
                return []
            }
            tracks = page.tracks
        case .album(let browseId), .artist(let browseId):
            let result = await client.collectionTracks(browseId: browseId)
            guard case .success(let found) = result else {
                if case .failure(let error) = result { note(error); errorMessage = error.userMessage }
                return []
            }
            tracks = found
        }
        return tracks.map(YouTubePlaylistVideo.init(track:))
    }

    // MARK: Pages — album, playlist, artist

    /// An album's page: its art, its artist and length lines, and its songs in track order.
    func albumPage(browseId: String) async -> MusicPageResult<YouTubeCollectionPage> {
        let result = await client.album(browseId: browseId)
        guard case .success(let page) = result else {
            if case .failure(let error) = result {
                note(error)
                return .failed(error.userMessage)
            }
            return .failed("The service did not return this album.")
        }
        let artistLine = page.album.artistLine
        return .loaded(YouTubeCollectionPage(
            kind: .album, id: browseId, title: page.album.title,
            subtitle: artistLine.isEmpty ? (page.album.subtitle ?? "Album") : artistLine,
            details: Self.lengthLine(page.details, songs: page.tracks.count),
            description: page.description,
            artworkURL: YouTubePlaylistVideo.url(page.album.artwork),
            editable: false,
            tracks: page.tracks.map(YouTubePlaylistVideo.init(track:)),
            next: page.next))
    }

    /// A playlist's page — a chart, a mix, or one of the listener's own, which it can edit.
    func playlistPage(id: String) async -> MusicPageResult<YouTubeCollectionPage> {
        let result = await client.playlist(playlistId: id)
        guard case .success(let page) = result else {
            if case .failure(let error) = result {
                note(error)
                return .failed(error.userMessage)
            }
            return .failed("The service did not return this playlist.")
        }
        let author = page.playlist.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .loaded(YouTubeCollectionPage(
            kind: .playlist, id: id, title: page.playlist.title,
            subtitle: author.isEmpty ? (page.playlist.subtitle ?? "Playlist") : author,
            details: Self.lengthLine(page.details, songs: page.tracks.count),
            description: page.description,
            artworkURL: YouTubePlaylistVideo.url(page.playlist.artwork),
            editable: page.editable,
            tracks: page.tracks.map(YouTubePlaylistVideo.init(track:)),
            next: page.next))
    }

    /// An artist's page: their face, how many listen, their top songs and every shelf.
    func artistPage(browseId: String) async -> MusicPageResult<YouTubeArtistDetail> {
        let result = await client.artist(browseId: browseId)
        guard case .success(let page) = result else {
            if case .failure(let error) = result {
                note(error)
                return .failed(error.userMessage)
            }
            return .failed("The service did not return this artist.")
        }
        let shelves = page.sections.enumerated().compactMap { index, section -> YouTubeMusicHomeShelf? in
            let items = section.items.compactMap(Self.homeItem)
            guard !items.isEmpty else { return nil }
            return YouTubeMusicHomeShelf(id: "artist-\(index)-\(section.title)", title: section.title, items: items)
        }
        return .loaded(YouTubeArtistDetail(
            id: browseId, name: page.artist.name,
            subtitle: page.monthlyAudience ?? page.artist.subtitle,
            subscribers: page.subscribers,
            description: page.description,
            artworkURL: YouTubePlaylistVideo.url(page.artist.artwork),
            topTracks: page.topTracks.map(YouTubePlaylistVideo.init(track:)),
            shelves: shelves))
    }

    /// The rest of an album's or a playlist's songs, from the token its page carried.
    func moreTracks(after token: PageToken) async -> MusicPageResult<(tracks: [YouTubePlaylistVideo], next: PageToken?)> {
        guard let continuation = YTMapping.continuation(token) else {
            return .failed("The service has no more of this list.")
        }
        let result = await client.tracksMore(continuation: continuation)
        guard case .success(let page) = result else {
            if case .failure(let error) = result {
                note(error)
                return .failed(error.userMessage)
            }
            return .failed("The service did not send the rest of this list.")
        }
        return .loaded((page.items.map(YouTubePlaylistVideo.init(track:)), page.next))
    }

    /// "9 songs • 43 minutes" when the service says it, else a count of what arrived.
    private static func lengthLine(_ details: String?, songs: Int) -> String {
        if let details = details?.trimmingCharacters(in: .whitespacesAndNewlines), !details.isEmpty {
            return details
        }
        return songs == 1 ? "1 song" : "\(songs) songs"
    }

    /// Songs as video rows: the playable tracks, in order.
    private static func videos(from items: [MediaEntity]) -> [YouTubePlaylistVideo] {
        items.compactMap { entity in
            if case .track(let track) = entity { return YouTubePlaylistVideo(track: track) }
            return nil
        }
    }
}
