// YTDomain.swift — AETHERCore
// AETHER's source-independent media model as Swift value types, mirroring
// core/model Media.kt + Pages.kt (the subset the iOS app uses).
// Pure Foundation. GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

/// How the source wants a track started (within its playlist, as a radio). Opaque outside the source.
public struct PlayContext: Hashable, Sendable {
    public let key: String?
    public let params: String?
    public init(key: String?, params: String?) {
        self.key = key; self.params = params
    }
}

/// How to get more of a list. Opaque: hand it back to the call that gave it.
public struct PageToken: Hashable, Sendable {
    public let value: String
    public init(_ value: String) { self.value = value }
}

public struct DomainAlbum: Hashable, Sendable, Identifiable {
    public let id: MediaId
    public let title: String
    public let artists: [ArtistRef]
    public let year: Int?
    public let artwork: Artwork
    public let type: String?
    public let explicit: Bool
    public let subtitle: String?
    public init(id: MediaId, title: String, artists: [ArtistRef], year: Int? = nil,
                artwork: Artwork = .none, type: String? = nil, explicit: Bool = false, subtitle: String? = nil) {
        self.id = id; self.title = title; self.artists = artists; self.year = year
        self.artwork = artwork; self.type = type; self.explicit = explicit; self.subtitle = subtitle
    }
    public var artistLine: String { artists.map(\.name).joined(separator: ", ") }
}

public struct DomainArtist: Hashable, Sendable, Identifiable {
    public let id: MediaId
    public let name: String
    public let artwork: Artwork
    public let subtitle: String?
    public init(id: MediaId, name: String, artwork: Artwork = .none, subtitle: String? = nil) {
        self.id = id; self.name = name; self.artwork = artwork; self.subtitle = subtitle
    }
    public var title: String { name }
}

public struct DomainPlaylist: Hashable, Sendable, Identifiable {
    public let id: MediaId
    public let title: String
    public let author: String?
    public let trackCount: Int?
    public let artwork: Artwork
    public let subtitle: String?
    public init(id: MediaId, title: String, author: String? = nil, trackCount: Int? = nil,
                artwork: Artwork = .none, subtitle: String? = nil) {
        self.id = id; self.title = title; self.author = author; self.trackCount = trackCount
        self.artwork = artwork; self.subtitle = subtitle
    }
}

public struct DomainPodcast: Hashable, Sendable, Identifiable {
    public let id: MediaId
    public let title: String
    public let author: String?
    public let artwork: Artwork
    public let subtitle: String?
    public init(id: MediaId, title: String, author: String? = nil, artwork: Artwork = .none, subtitle: String? = nil) {
        self.id = id; self.title = title; self.author = author; self.artwork = artwork; self.subtitle = subtitle
    }
}

/// A tile that opens a page: a mood, a genre, one of Explore's entries.
public struct DomainLink: Hashable, Sendable {
    public let title: String
    public let destination: Destination
    /// ARGB, for moods and genres.
    public let color: Int64?
    /// The source's icon name, for Explore's entries.
    public let icon: String?
    public init(title: String, destination: Destination, color: Int64? = nil, icon: String? = nil) {
        self.title = title; self.destination = destination; self.color = color; self.icon = icon
    }
}

/// A destination in some source (for YouTube Music: source "ytm", key = browse id).
public struct Destination: Hashable, Sendable {
    public let source: String
    public let key: String
    public let params: String?
    public init(source: String, key: String, params: String? = nil) {
        self.source = source; self.key = key; self.params = params
    }
}

/// Anything a section, grid or result list can hold.
public enum MediaEntity: Hashable, Sendable {
    case track(Track)
    case album(DomainAlbum)
    case artist(DomainArtist)
    case playlist(DomainPlaylist)
    case podcast(DomainPodcast)
    case link(DomainLink)

    public var title: String {
        switch self {
        case .track(let t): return t.title
        case .album(let a): return a.title
        case .artist(let a): return a.title
        case .playlist(let p): return p.title
        case .podcast(let p): return p.title
        case .link(let l): return l.title
        }
    }
    public var subtitle: String? {
        switch self {
        case .track(let t): return t.subtitle ?? (t.artistLine.isEmpty ? nil : t.artistLine)
        case .album(let a): return a.subtitle ?? a.artistLine
        case .artist(let a): return a.subtitle
        case .playlist(let p): return p.subtitle
        case .podcast(let p): return p.subtitle
        case .link: return nil
        }
    }
    public var artwork: Artwork {
        switch self {
        case .track(let t): return t.artwork
        case .album(let a): return a.artwork
        case .artist(let a): return a.artwork
        case .playlist(let p): return p.artwork
        case .podcast(let p): return p.artwork
        case .link: return .none
        }
    }
    public var identity: String {
        switch self {
        case .track(let t): return "t:\(t.id.value)"
        case .album(let a): return "a:\(a.id.value)"
        case .artist(let a): return "r:\(a.id.value)"
        case .playlist(let p): return "p:\(p.id.value)"
        case .podcast(let p): return "c:\(p.id.value)"
        case .link(let l): return "l:\(l.destination.key):\(l.destination.params ?? "null")"
        }
    }
    public var id: String { identity }
}

public enum SectionStyle: String, Sendable {
    case carousel, rows, list, grid
}

public struct FeedSection: Hashable, Sendable {
    public let title: String
    public let items: [MediaEntity]
    public let strapline: String?
    public let style: SectionStyle
    public let wide: Bool
    public let more: Destination?
    public init(title: String, items: [MediaEntity], strapline: String? = nil,
                style: SectionStyle = .carousel, wide: Bool = false, more: Destination? = nil) {
        self.title = title; self.items = items; self.strapline = strapline
        self.style = style; self.wide = wide; self.more = more
    }
}

public struct FeedFilter: Hashable, Sendable {
    public let title: String
    public let destination: Destination
    public init(title: String, destination: Destination) {
        self.title = title; self.destination = destination
    }
}

public struct Feed: Sendable {
    public let sections: [FeedSection]
    public let title: String?
    public let filters: [FeedFilter]
    public let backdrop: Artwork
    public let next: PageToken?
    public init(sections: [FeedSection], title: String? = nil, filters: [FeedFilter] = [],
                backdrop: Artwork = .none, next: PageToken? = nil) {
        self.sections = sections; self.title = title; self.filters = filters
        self.backdrop = backdrop; self.next = next
    }
}

public struct ExploreFeed: Sendable {
    public let links: [DomainLink]
    public let sections: [FeedSection]
    public init(links: [DomainLink], sections: [FeedSection]) {
        self.links = links; self.sections = sections
    }
}

public struct DomainCountry: Hashable, Sendable {
    public let code: String
    public let name: String
    public init(code: String, name: String) {
        self.code = code; self.name = name
    }
}

public struct ChartsFeed: Sendable {
    public let country: DomainCountry?
    public let countries: [DomainCountry]
    public let sections: [FeedSection]
    public init(country: DomainCountry?, countries: [DomainCountry], sections: [FeedSection]) {
        self.country = country; self.countries = countries; self.sections = sections
    }
}

public struct DomainMoodGroup: Hashable, Sendable {
    public let title: String
    public let moods: [DomainLink]
    public init(title: String, moods: [DomainLink]) {
        self.title = title; self.moods = moods
    }
}

public struct AlbumPage: Sendable {
    public let album: DomainAlbum
    public let tracks: [Track]
    public let details: String?
    public let description: String?
    public let next: PageToken?
    public init(album: DomainAlbum, tracks: [Track], details: String? = nil, description: String? = nil, next: PageToken? = nil) {
        self.album = album; self.tracks = tracks; self.details = details; self.description = description; self.next = next
    }
}

public struct PlaylistPage: Sendable {
    public let playlist: DomainPlaylist
    public let tracks: [Track]
    public let details: String?
    public let description: String?
    public let next: PageToken?
    public let editable: Bool
    public init(playlist: DomainPlaylist, tracks: [Track], details: String? = nil, description: String? = nil,
                next: PageToken? = nil, editable: Bool = false) {
        self.playlist = playlist; self.tracks = tracks; self.details = details
        self.description = description; self.next = next; self.editable = editable
    }
}

public struct ArtistPage: Sendable {
    public let artist: DomainArtist
    public let description: String?
    public let subscribers: String?
    public let monthlyAudience: String?
    public let sections: [FeedSection]
    public let topTracks: [Track]
    public let radio: PlayContext?
    public let shuffle: PlayContext?
    public init(artist: DomainArtist, description: String? = nil, subscribers: String? = nil,
                monthlyAudience: String? = nil, sections: [FeedSection] = [], topTracks: [Track] = [],
                radio: PlayContext? = nil, shuffle: PlayContext? = nil) {
        self.artist = artist; self.description = description; self.subscribers = subscribers
        self.monthlyAudience = monthlyAudience; self.sections = sections
        self.topTracks = topTracks; self.radio = radio; self.shuffle = shuffle
    }
}

public struct DomainSearchFilter: Hashable, Sendable {
    public let label: String
    /// The service's own parameters (passed back as `params`).
    public let key: String
    public init(label: String, key: String) {
        self.label = label; self.key = key
    }
}

public struct SearchResults: Sendable {
    public let items: [MediaEntity]
    public let filters: [DomainSearchFilter]
    public let next: PageToken?
    public init(items: [MediaEntity], filters: [DomainSearchFilter], next: PageToken? = nil) {
        self.items = items; self.filters = filters; self.next = next
    }
}

public struct Suggestions: Sendable {
    public let queries: [String]
    public let items: [MediaEntity]
    public init(queries: [String], items: [MediaEntity]) {
        self.queries = queries; self.items = items
    }
}

public struct UpNext: Sendable {
    public let tracks: [Track]
    public let next: PageToken?
    public let lyrics: Destination?
    public let related: Destination?
    public init(tracks: [Track], next: PageToken? = nil, lyrics: Destination? = nil, related: Destination? = nil) {
        self.tracks = tracks; self.next = next; self.lyrics = lyrics; self.related = related
    }
}

public struct LyricLine: Hashable, Sendable {
    public let startMs: Int64
    public let text: String
    public init(startMs: Int64, text: String) {
        self.startMs = startMs; self.text = text
    }
}

public struct LyricsText: Sendable {
    public let text: String
    public let source: String?
    public let synced: [LyricLine]?
    public init(text: String, source: String? = nil, synced: [LyricLine]? = nil) {
        self.text = text; self.source = source; self.synced = synced
    }
}

public struct ListenerAccount: Hashable, Sendable {
    public let name: String
    public let handle: String?
    public let photo: Artwork
    public init(name: String, handle: String?, photo: Artwork) {
        self.name = name; self.handle = handle; self.photo = photo
    }
}

public struct HistoryEntry: Hashable, Sendable {
    public let track: Track
    public let period: String?
    public init(track: Track, period: String?) {
        self.track = track; self.period = period
    }
}

public struct DomainPage<T: Sendable>: Sendable {
    public let items: [T]
    public let next: PageToken?
    public init(items: [T], next: PageToken? = nil) {
        self.items = items; self.next = next
    }
}
