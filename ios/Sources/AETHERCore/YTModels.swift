// YTModels.swift — AETHERCore
// What YouTube Music's pages contain, as the app sees them. Direct port of
// ytmusic/.../Models.kt. Ids are the service's own: a video id for anything playable,
// a browse id ("MPRE…" album, "UC…" artist, "VL…" playlist) for pages.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

/// How a playable item sounds and looks: an audio track, a music video, another video, or a podcast episode.
public enum YTMediaKind: String, Sendable {
    case song, musicVideo, video, episode
}

/// One size of an image. Lists of these are sorted smallest first; see `urlFor`.
public struct YTThumbnail: Hashable, Sendable {
    public let url: String
    public let width: Int
    public let height: Int
    public init(url: String, width: Int, height: Int) {
        self.url = url; self.width = width; self.height = height
    }
}

/// A name, with the browse id of its page when it links somewhere.
public struct YTRef: Hashable, Sendable {
    public let name: String
    public let browseId: String?
    public init(_ name: String, _ browseId: String? = nil) {
        self.name = name; self.browseId = browseId
    }
}

/// Where a tile, chip or "More" goes: a page id and the page's own parameters.
public struct YTDestination: Hashable, Sendable {
    public let browseId: String
    public let params: String?
    public init(_ browseId: String, _ params: String? = nil) {
        self.browseId = browseId; self.params = params
    }
}

/// What starts playing: a song, a playlist (from one song in it), with the service's own parameters.
public struct YTWatchTarget: Hashable, Sendable {
    public let videoId: String?
    public let playlistId: String?
    public let params: String?
    public init(videoId: String? = nil, playlistId: String? = nil, params: String? = nil) {
        self.videoId = videoId; self.playlistId = playlistId; self.params = params
    }
    /// A song's radio: the song, then music like it, as "Start radio" plays it.
    public static func radio(_ videoId: String) -> YTWatchTarget {
        YTWatchTarget(videoId: videoId, playlistId: "RDAMVM\(videoId)", params: "wAEB")
    }
}

/// How to get more of a list. Opaque to the app: hand it back to the call that gave it.
public struct YTContinuation: Hashable, Sendable {
    public let token: String
    public let inBody: Bool
    public init(_ token: String, inBody: Bool) {
        self.token = token; self.inBody = inBody
    }
}

public struct YTPage<T>: Sendable where T: Sendable {
    public let items: [T]
    public let continuation: YTContinuation?
    public init(items: [T], continuation: YTContinuation?) {
        self.items = items; self.continuation = continuation
    }
}

public struct YTSong: Hashable, Sendable {
    public let videoId: String
    public let title: String
    public let artists: [YTRef]
    public let album: YTRef?
    public let durationMs: Int64?
    public let thumbnails: [YTThumbnail]
    public let explicit: Bool
    public let kind: YTMediaKind
    public let subtitle: String?
    public let plays: String?
    public let playlistId: String?
    public let playParams: String?
    public let setVideoId: String?
    public let playable: Bool
    public let trackNumber: Int?
    public let year: Int?
    public init(videoId: String, title: String, artists: [YTRef], album: YTRef? = nil,
                durationMs: Int64? = nil, thumbnails: [YTThumbnail] = [], explicit: Bool = false,
                kind: YTMediaKind = .song, subtitle: String? = nil, plays: String? = nil,
                playlistId: String? = nil, playParams: String? = nil, setVideoId: String? = nil,
                playable: Bool = true, trackNumber: Int? = nil, year: Int? = nil) {
        self.videoId = videoId; self.title = title; self.artists = artists; self.album = album
        self.durationMs = durationMs; self.thumbnails = thumbnails; self.explicit = explicit
        self.kind = kind; self.subtitle = subtitle; self.plays = plays
        self.playlistId = playlistId; self.playParams = playParams; self.setVideoId = setVideoId
        self.playable = playable; self.trackNumber = trackNumber; self.year = year
    }
    /// What tapping it plays, as the page says: the song within its playlist or radio, else its own radio.
    public var watchTarget: YTWatchTarget {
        if let playlistId { return YTWatchTarget(videoId: videoId, playlistId: playlistId, params: playParams) }
        return YTWatchTarget.radio(videoId)
    }
}

public struct YTAlbum: Hashable, Sendable {
    public let browseId: String
    public let title: String
    public let artists: [YTRef]
    public let year: Int?
    public let thumbnails: [YTThumbnail]
    public let explicit: Bool
    public let type: String?
    public let subtitle: String?
    public init(browseId: String, title: String, artists: [YTRef], year: Int? = nil,
                thumbnails: [YTThumbnail] = [], explicit: Bool = false, type: String? = nil,
                subtitle: String? = nil) {
        self.browseId = browseId; self.title = title; self.artists = artists; self.year = year
        self.thumbnails = thumbnails; self.explicit = explicit; self.type = type; self.subtitle = subtitle
    }
}

public struct YTArtist: Hashable, Sendable {
    public let browseId: String
    public let title: String
    public let thumbnails: [YTThumbnail]
    public let subtitle: String?
    public init(browseId: String, title: String, thumbnails: [YTThumbnail] = [], subtitle: String? = nil) {
        self.browseId = browseId; self.title = title; self.thumbnails = thumbnails; self.subtitle = subtitle
    }
}

public struct YTPlaylist: Hashable, Sendable {
    public let playlistId: String
    public let title: String
    public let author: String?
    public let trackCount: Int?
    public let thumbnails: [YTThumbnail]
    public let subtitle: String?
    public init(playlistId: String, title: String, author: String? = nil, trackCount: Int? = nil,
                thumbnails: [YTThumbnail] = [], subtitle: String? = nil) {
        self.playlistId = playlistId; self.title = title; self.author = author
        self.trackCount = trackCount; self.thumbnails = thumbnails; self.subtitle = subtitle
    }
}

public struct YTPodcast: Hashable, Sendable {
    public let browseId: String
    public let title: String
    public let author: String?
    public let thumbnails: [YTThumbnail]
    public let subtitle: String?
    public init(browseId: String, title: String, author: String? = nil,
                thumbnails: [YTThumbnail] = [], subtitle: String? = nil) {
        self.browseId = browseId; self.title = title; self.author = author
        self.thumbnails = thumbnails; self.subtitle = subtitle
    }
}

public struct YTLink: Hashable, Sendable {
    public let title: String
    public let destination: YTDestination
    /// The tile's stripe colour as ARGB, for moods and genres.
    public let color: Int64?
    /// The service's icon name ("TRENDING_UP", "MUSIC_NEW_RELEASE"…), for Explore's entries.
    public let icon: String?
    public init(title: String, destination: YTDestination, color: Int64? = nil, icon: String? = nil) {
        self.title = title; self.destination = destination; self.color = color; self.icon = icon
    }
}

public enum YTItem: Hashable, Sendable {
    case song(YTSong)
    case album(YTAlbum)
    case artist(YTArtist)
    case playlist(YTPlaylist)
    case podcast(YTPodcast)
    case link(YTLink)

    public var title: String {
        switch self {
        case .song(let s): return s.title
        case .album(let a): return a.title
        case .artist(let a): return a.title
        case .playlist(let p): return p.title
        case .podcast(let p): return p.title
        case .link(let l): return l.title
        }
    }
    public var subtitle: String? {
        switch self {
        case .song(let s): return s.subtitle
        case .album(let a): return a.subtitle
        case .artist(let a): return a.subtitle
        case .playlist(let p): return p.subtitle
        case .podcast(let p): return p.subtitle
        case .link: return nil
        }
    }
    public var thumbnails: [YTThumbnail] {
        switch self {
        case .song(let s): return s.thumbnails
        case .album(let a): return a.thumbnails
        case .artist(let a): return a.thumbnails
        case .playlist(let p): return p.thumbnails
        case .podcast(let p): return p.thumbnails
        case .link: return []
        }
    }
}

/// How a shelf lays out its items, as the service does.
public enum YTShelfStyle: String, Sendable {
    case carousel, rows, list, grid
}

public struct YTShelf: Hashable, Sendable {
    public let title: String
    public let items: [YTItem]
    public let strapline: String?
    public let style: YTShelfStyle
    public let wide: Bool
    public let more: YTDestination?
    public init(title: String, items: [YTItem], strapline: String? = nil,
                style: YTShelfStyle = .carousel, wide: Bool = false, more: YTDestination? = nil) {
        self.title = title; self.items = items; self.strapline = strapline
        self.style = style; self.wide = wide; self.more = more
    }
}

public struct YTChip: Hashable, Sendable {
    public let title: String
    public let destination: YTDestination
    public init(title: String, destination: YTDestination) {
        self.title = title; self.destination = destination
    }
}

public struct YTHomePage: Sendable {
    public let shelves: [YTShelf]
    public let chips: [YTChip]
    public let background: [YTThumbnail]
    public let continuation: YTContinuation?
    public init(shelves: [YTShelf], chips: [YTChip] = [], background: [YTThumbnail] = [],
                continuation: YTContinuation? = nil) {
        self.shelves = shelves; self.chips = chips; self.background = background
        self.continuation = continuation
    }
}

public struct YTExplorePage: Sendable {
    public let links: [YTLink]
    public let shelves: [YTShelf]
    public init(links: [YTLink], shelves: [YTShelf]) {
        self.links = links; self.shelves = shelves
    }
}

public struct YTCountry: Hashable, Sendable {
    public let code: String
    public let name: String
    public init(_ code: String, _ name: String) {
        self.code = code; self.name = name
    }
}

public struct YTChartsPage: Sendable {
    public let country: YTCountry?
    public let countries: [YTCountry]
    public let shelves: [YTShelf]
    public init(country: YTCountry?, countries: [YTCountry], shelves: [YTShelf]) {
        self.country = country; self.countries = countries; self.shelves = shelves
    }
}

public struct YTMoodGroup: Hashable, Sendable {
    public let title: String
    public let moods: [YTLink]
    public init(title: String, moods: [YTLink]) {
        self.title = title; self.moods = moods
    }
}

public struct YTBrowsePage: Sendable {
    public let title: String?
    public let shelves: [YTShelf]
    public let continuation: YTContinuation?
    public init(title: String?, shelves: [YTShelf], continuation: YTContinuation? = nil) {
        self.title = title; self.shelves = shelves; self.continuation = continuation
    }
}

public struct YTCollection: Sendable {
    public let title: String
    public let subtitle: String?
    public let secondSubtitle: String?
    public let description: String?
    public let artists: [YTRef]
    public let year: Int?
    public let thumbnails: [YTThumbnail]
    public let tracks: [YTSong]
    public let playlistId: String?
    public let trackCount: Int?
    public let continuation: YTContinuation?
    public let isAlbum: Bool
    public let editable: Bool
    public init(title: String, subtitle: String?, secondSubtitle: String?, description: String?,
                artists: [YTRef], year: Int?, thumbnails: [YTThumbnail], tracks: [YTSong],
                playlistId: String?, trackCount: Int?, continuation: YTContinuation?,
                isAlbum: Bool, editable: Bool = false) {
        self.title = title; self.subtitle = subtitle; self.secondSubtitle = secondSubtitle
        self.description = description; self.artists = artists; self.year = year
        self.thumbnails = thumbnails; self.tracks = tracks; self.playlistId = playlistId
        self.trackCount = trackCount; self.continuation = continuation
        self.isAlbum = isAlbum; self.editable = editable
    }
}

public struct YTArtistPage: Sendable {
    public let name: String
    public let description: String?
    public let subscribers: String?
    public let monthlyAudience: String?
    public let thumbnails: [YTThumbnail]
    public let shelves: [YTShelf]
    public let songs: [YTSong]
    public let songsPlaylistId: String?
    public let albums: [YTAlbum]
    public let singles: [YTAlbum]
    public let videos: [YTSong]
    public let playlists: [YTPlaylist]
    public let related: [YTArtist]
    public let radio: YTWatchTarget?
    public let shuffle: YTWatchTarget?
    public init(name: String, description: String?, subscribers: String?, monthlyAudience: String?,
                thumbnails: [YTThumbnail], shelves: [YTShelf], songs: [YTSong],
                songsPlaylistId: String?, albums: [YTAlbum], singles: [YTAlbum], videos: [YTSong],
                playlists: [YTPlaylist], related: [YTArtist], radio: YTWatchTarget?,
                shuffle: YTWatchTarget?) {
        self.name = name; self.description = description; self.subscribers = subscribers
        self.monthlyAudience = monthlyAudience; self.thumbnails = thumbnails; self.shelves = shelves
        self.songs = songs; self.songsPlaylistId = songsPlaylistId; self.albums = albums
        self.singles = singles; self.videos = videos; self.playlists = playlists
        self.related = related; self.radio = radio; self.shuffle = shuffle
    }
}

public struct YTSearchFilter: Hashable, Sendable {
    public let label: String
    public let params: String
    public init(label: String, params: String) {
        self.label = label; self.params = params
    }
}

public struct YTSearchPage: Sendable {
    public let items: [YTItem]
    public let filters: [YTSearchFilter]
    public let continuation: YTContinuation?
    public let noResults: Bool
    public init(items: [YTItem], filters: [YTSearchFilter], continuation: YTContinuation?, noResults: Bool) {
        self.items = items; self.filters = filters; self.continuation = continuation; self.noResults = noResults
    }
}

public struct YTSuggestions: Sendable {
    public let queries: [String]
    public let items: [YTItem]
    public init(queries: [String], items: [YTItem]) {
        self.queries = queries; self.items = items
    }
}

public struct YTUpNext: Sendable {
    public let songs: [YTSong]
    public let continuation: YTContinuation?
    public let lyrics: YTDestination?
    public let related: YTDestination?
    public init(songs: [YTSong], continuation: YTContinuation?, lyrics: YTDestination?, related: YTDestination?) {
        self.songs = songs; self.continuation = continuation; self.lyrics = lyrics; self.related = related
    }
}

public struct YTLyrics: Hashable, Sendable {
    public let text: String
    public let source: String?
    public init(text: String, source: String?) {
        self.text = text; self.source = source
    }
}

public struct YTAccount: Hashable, Sendable {
    public let name: String
    public let handle: String?
    public let photo: [YTThumbnail]
    public init(name: String, handle: String?, photo: [YTThumbnail]) {
        self.name = name; self.handle = handle; self.photo = photo
    }
}

public struct YTHistoryItem: Hashable, Sendable {
    public let song: YTSong
    public let period: String?
    public init(song: YTSong, period: String?) {
        self.song = song; self.period = period
    }
}
