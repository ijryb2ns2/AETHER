// YTSourceMapping.swift — AETHERCore
// YouTube Music's answers as AETHER's model. Direct port of
// sources/youtube/.../Mapping.kt (plus YtResult.kt's error mapping).
// Ids are `ytm:` plus the service's own key: a video id for tracks, a browse id for
// albums (MPRE…), artists (UC…) and shows, a playlist id (no VL) for playlists.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

public enum YTSource {
    public static let source = "ytm"
    public static func id(_ key: String) -> MediaId { .of(source: source, key: key) }
}

/// What a catalogue call answers: a value, or why there is none.
public enum YTError: Error, Equatable, Sendable {
    /// No connection at all.
    case offline
    /// The connection failed part way, or timed out.
    case network
    /// The service answered with an error, or with something that couldn't be read (code nil).
    case server(Int?)
    /// Too many requests: wait `retryAfterMs` when the service says how long.
    case rateLimited(retryAfterMs: Int64?)
    /// This needs a signed-in account.
    case authRequired
    /// The account's session has ended; sign in again.
    case authExpired
    /// The page, album, artist or playlist doesn't exist (or no longer does).
    case notFound(String)
    /// Known, but not playable here (region, age, gone from every stream).
    case notPlayable(String?)

    public var userMessage: String {
        switch self {
        case .offline: return "You're offline. Connect to load YouTube Music."
        case .network: return "The connection to YouTube Music failed. Try again."
        case .rateLimited: return "YouTube Music asked AETHER to slow down. Try again in a moment."
        case .authRequired: return "Sign in to YouTube Music to use this."
        case .authExpired: return "Your YouTube Music sign-in has expired. Sign in again."
        case .notFound: return "That isn't on YouTube Music any more."
        case .notPlayable(let reason):
            return reason.map { "This can't be played here (\($0))." } ?? "This can't be played here."
        case .server(.some(let code)): return "YouTube Music request failed (HTTP \(code))."
        case .server(.none): return "YouTube Music returned an answer AETHER couldn't read."
        }
    }
}

public enum YTResult<T> {
    case success(T)
    case failure(YTError)

    public var value: T? { if case .success(let v) = self { return v } else { return nil } }
    public var error: YTError? { if case .failure(let e) = self { return e } else { return nil } }

    public func map<R>(_ transform: (T) -> R) -> YTResult<R> {
        switch self {
        case .success(let v): return .success(transform(v))
        case .failure(let e): return .failure(e)
        }
    }
    public func flatMap<R>(_ transform: (T) -> YTResult<R>) -> YTResult<R> {
        switch self {
        case .success(let v): return transform(v)
        case .failure(let e): return .failure(e)
        }
    }
}

// MARK: - Mapping

public enum YTMapping {
    /// Continuations travel as page tokens: "b:" when the token goes in the body, "q:" in the query.
    public static func token(_ continuation: YTContinuation?) -> PageToken? {
        guard let continuation else { return nil }
        return PageToken((continuation.inBody ? "b:" : "q:") + continuation.token)
    }
    public static func continuation(_ token: PageToken?) -> YTContinuation? {
        guard let token, token.value.count >= 2 else { return nil }
        return YTContinuation(String(token.value.dropFirst(2)), inBody: token.value.hasPrefix("b:"))
    }

    public static func destination(_ destination: YTDestination) -> Destination {
        Destination(source: YTSource.source, key: destination.browseId, params: destination.params)
    }
    public static func ytDestination(_ destination: Destination) -> YTDestination {
        YTDestination(destination.key, destination.params)
    }

    public static func artistRef(_ ref: YTRef) -> ArtistRef {
        ArtistRef(name: ref.name, id: ref.browseId.map(YTSource.id))
    }

    public static func track(_ song: YTSong) -> Track {
        Track(id: YTSource.id(song.videoId), title: song.title,
              artists: song.artists.map(artistRef),
              album: song.album.map { AlbumRef(title: $0.name, id: $0.browseId.map(YTSource.id)) },
              durationMs: song.durationMs, artwork: song.thumbnails.toArtwork(),
              kind: { switch song.kind {
                  case .song: return .song
                  case .musicVideo: return .musicVideo
                  case .video: return .video
                  case .episode: return .episode
              } }(),
              explicit: song.explicit, trackNumber: song.trackNumber, year: song.year,
              plays: song.plays, available: song.playable,
              context: (song.playlistId != nil || song.playParams != nil) ? PlayContext(key: song.playlistId, params: song.playParams) : nil,
              subtitle: song.subtitle, entryId: song.setVideoId)
    }

    public static func album(_ album: YTAlbum) -> DomainAlbum {
        DomainAlbum(id: YTSource.id(album.browseId), title: album.title,
                    artists: album.artists.map(artistRef), year: album.year,
                    artwork: album.thumbnails.toArtwork(), type: album.type,
                    explicit: album.explicit, subtitle: album.subtitle)
    }

    public static func artist(_ artist: YTArtist) -> DomainArtist {
        DomainArtist(id: YTSource.id(artist.browseId), name: artist.title,
                     artwork: artist.thumbnails.toArtwork(), subtitle: artist.subtitle)
    }

    public static func playlist(_ playlist: YTPlaylist) -> DomainPlaylist {
        DomainPlaylist(id: YTSource.id(playlist.playlistId), title: playlist.title,
                       author: playlist.author, trackCount: playlist.trackCount,
                       artwork: playlist.thumbnails.toArtwork(), subtitle: playlist.subtitle)
    }

    public static func podcast(_ podcast: YTPodcast) -> DomainPodcast {
        DomainPodcast(id: YTSource.id(podcast.browseId), title: podcast.title,
                      author: podcast.author, artwork: podcast.thumbnails.toArtwork(),
                      subtitle: podcast.subtitle)
    }

    public static func link(_ link: YTLink) -> DomainLink {
        DomainLink(title: link.title, destination: destination(link.destination),
                   color: link.color, icon: link.icon)
    }

    public static func entity(_ item: YTItem) -> MediaEntity {
        switch item {
        case .song(let s): return .track(track(s))
        case .album(let a): return .album(album(a))
        case .artist(let a): return .artist(artist(a))
        case .playlist(let p): return .playlist(playlist(p))
        case .podcast(let p): return .podcast(podcast(p))
        case .link(let l): return .link(link(l))
        }
    }

    public static func section(_ shelf: YTShelf) -> FeedSection {
        FeedSection(title: shelf.title, items: shelf.items.map(entity), strapline: shelf.strapline,
                    style: { switch shelf.style {
                        case .carousel: return .carousel
                        case .rows: return .rows
                        case .list: return .list
                        case .grid: return .grid
                    } }(),
                    wide: shelf.wide, more: shelf.more.map(destination))
    }

    public static func feed(_ page: YTHomePage) -> Feed {
        Feed(sections: page.shelves.map(section),
             filters: page.chips.map { FeedFilter(title: $0.title, destination: destination($0.destination)) },
             backdrop: page.background.toArtwork(), next: token(page.continuation))
    }

    public static func browsePage(_ page: YTBrowsePage) -> Feed {
        Feed(sections: page.shelves.map(section), title: page.title, next: token(page.continuation))
    }

    public static func explore(_ page: YTExplorePage) -> ExploreFeed {
        ExploreFeed(links: page.links.map(link), sections: page.shelves.map(section))
    }

    public static func charts(_ page: YTChartsPage) -> ChartsFeed {
        ChartsFeed(country: page.country.map { DomainCountry(code: $0.code, name: $0.name) },
                   countries: page.countries.map { DomainCountry(code: $0.code, name: $0.name) },
                   sections: page.shelves.map(section))
    }

    public static func moods(_ groups: [YTMoodGroup]) -> [DomainMoodGroup] {
        groups.map { DomainMoodGroup(title: $0.title, moods: $0.moods.map(link)) }
    }

    public static func albumPage(_ collection: YTCollection, browseId: String) -> AlbumPage {
        let albumThumbs = collection.thumbnails.toArtwork()
        let albumRef = DomainAlbum(id: YTSource.id(browseId), title: collection.title,
                                   artists: collection.artists.map(artistRef), year: collection.year,
                                   artwork: albumThumbs, explicit: false, subtitle: collection.subtitle)
        // Album rows rarely carry their own art or album: they're the album's.
        let tracks = collection.tracks.map { song -> Track in
            let t = track(song)
            return Track(id: t.id, title: t.title,
                         artists: t.artists.isEmpty ? collection.artists.map(artistRef) : t.artists,
                         album: t.album ?? AlbumRef(title: collection.title, id: YTSource.id(browseId)),
                         durationMs: t.durationMs,
                         artwork: t.artwork.isEmpty ? albumThumbs : t.artwork,
                         kind: t.kind, explicit: t.explicit, trackNumber: t.trackNumber, year: t.year,
                         plays: t.plays, available: t.available,
                         context: t.context ?? collection.playlistId.map { PlayContext(key: $0, params: nil) },
                         subtitle: t.subtitle, entryId: t.entryId)
        }
        return AlbumPage(album: albumRef, tracks: tracks, details: collection.secondSubtitle,
                         description: collection.description, next: token(collection.continuation))
    }

    public static func playlistPage(_ collection: YTCollection, playlistId: String) -> PlaylistPage {
        let playlist = DomainPlaylist(id: YTSource.id(playlistId), title: collection.title,
                                      author: collection.artists.first?.name, trackCount: collection.trackCount,
                                      artwork: collection.thumbnails.toArtwork(), subtitle: collection.subtitle)
        let tracks = collection.tracks.map { song -> Track in
            let t = track(song)
            return Track(id: t.id, title: t.title, artists: t.artists, album: t.album,
                         durationMs: t.durationMs, artwork: t.artwork, kind: t.kind, explicit: t.explicit,
                         trackNumber: t.trackNumber, year: t.year, plays: t.plays, available: t.available,
                         context: t.context ?? PlayContext(key: playlistId, params: nil), subtitle: t.subtitle,
                         entryId: t.entryId)
        }
        return PlaylistPage(playlist: playlist, tracks: tracks, details: collection.secondSubtitle,
                            description: collection.description, next: token(collection.continuation),
                            editable: collection.editable)
    }

    public static func artistPage(_ page: YTArtistPage, browseId: String) -> ArtistPage {
        ArtistPage(artist: DomainArtist(id: YTSource.id(browseId), name: page.name,
                                        artwork: page.thumbnails.toArtwork(), subtitle: page.monthlyAudience),
                   description: page.description, subscribers: page.subscribers,
                   monthlyAudience: page.monthlyAudience, sections: page.shelves.map(section),
                   topTracks: page.songs.map(track),
                   radio: page.radio.map { PlayContext(key: $0.playlistId, params: $0.params) },
                   shuffle: page.shuffle.map { PlayContext(key: $0.playlistId, params: $0.params) })
    }

    public static func search(_ page: YTSearchPage) -> SearchResults {
        SearchResults(items: page.items.map(entity),
                      filters: page.filters.map { DomainSearchFilter(label: $0.label, key: $0.params) },
                      next: token(page.continuation))
    }

    public static func suggestions(_ page: YTSuggestions) -> Suggestions {
        Suggestions(queries: page.queries, items: page.items.map(entity))
    }

    public static func upNext(_ page: YTUpNext) -> UpNext {
        UpNext(tracks: page.songs.map(track), next: token(page.continuation),
               lyrics: page.lyrics.map(destination), related: page.related.map(destination))
    }

    public static func lyrics(_ lyrics: YTLyrics) -> LyricsText {
        LyricsText(text: lyrics.text, source: lyrics.source)
    }

    public static func account(_ account: YTAccount) -> ListenerAccount {
        ListenerAccount(name: account.name, handle: account.handle, photo: account.photo.toArtwork())
    }

    public static func history(_ items: [YTHistoryItem]) -> [HistoryEntry] {
        items.map { HistoryEntry(track: track($0.song), period: $0.period) }
    }
}
