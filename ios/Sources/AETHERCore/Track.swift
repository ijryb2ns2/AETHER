// Track.swift — AETHERCore
// Mirrors core/model Media.kt (Track, Artwork, MediaId) as Swift value types.
// Pure Foundation: no SwiftUI, no UIKit. Testable on Linux/macOS via SwiftPM.
// GPL-3.0 — ported from AETHER (GHOSTxASR/AETHER), see LICENSE at repo root.

import Foundation

/// A source-qualified id: `fake:track-01`. The part after `:` belongs to the source.
public struct MediaId: Hashable, Equatable, Sendable {
    public let value: String
    public init(_ value: String) { self.value = value }
    public var source: String { value.split(separator: ":", maxSplits: 1).first.map(String.init) ?? value }
    public var key: String {
        guard let idx = value.firstIndex(of: ":") else { return value }
        return String(value[value.index(after: idx)...])
    }
    public static func of(source: String, key: String) -> MediaId { MediaId("\(source):\(key)") }
}

public enum MediaKind: String, Sendable, CaseIterable {
    case song, musicVideo, video, episode
}

public struct ArtworkSize: Hashable, Equatable, Sendable {
    public let url: String
    public let width: Int
    public let height: Int
    public init(url: String, width: Int = 0, height: Int = 0) {
        self.url = url; self.width = width; self.height = height
    }
}

public struct Artwork: Hashable, Equatable, Sendable {
    public let sizes: [ArtworkSize]
    public init(sizes: [ArtworkSize] = []) { self.sizes = sizes }
    public var isEmpty: Bool { sizes.isEmpty }
    public static let none = Artwork(sizes: [])
    public static func single(url: String, width: Int = 0, height: Int = 0) -> Artwork {
        Artwork(sizes: [ArtworkSize(url: url, width: width, height: height)])
    }
    /// The smallest size at least `px` wide, else the largest there is.
    public func url(px: Int) -> String? {
        sizes.first(where: { $0.width >= px })?.url ?? sizes.last?.url
    }
    public var aspect: Float {
        guard let s = sizes.last, s.width > 0, s.height > 0 else { return 1 }
        return Float(s.width) / Float(s.height)
    }
}

public struct ArtistRef: Hashable, Equatable, Sendable {
    public let name: String
    public let id: MediaId?
    public init(name: String, id: MediaId? = nil) { self.name = name; self.id = id }
}

public struct AlbumRef: Hashable, Equatable, Sendable {
    public let title: String
    public let id: MediaId?
    public init(title: String, id: MediaId? = nil) { self.title = title; self.id = id }
}

/// One playable item. Fake-data stage: `artwork` may name a bundled asset, not a URL.
public struct Track: Hashable, Equatable, Sendable, Identifiable {
    public let id: MediaId
    public let title: String
    public let artists: [ArtistRef]
    public let album: AlbumRef?
    public let durationMs: Int64?
    public let artwork: Artwork
    public let kind: MediaKind
    public let explicit: Bool
    public let trackNumber: Int?
    public let year: Int?
    public let plays: String?
    public let available: Bool
    /// How the source wants the track started (its playlist or radio), when it says.
    public let context: PlayContext?
    /// The detail line as the source writes it, when it differs from the artist names.
    public let subtitle: String?
    /// The track's own entry id inside a playlist (the service's `setVideoId`), for removing it.
    public let entryId: String?

    public init(
        id: MediaId,
        title: String,
        artists: [ArtistRef],
        album: AlbumRef? = nil,
        durationMs: Int64? = nil,
        artwork: Artwork = .none,
        kind: MediaKind = .song,
        explicit: Bool = false,
        trackNumber: Int? = nil,
        year: Int? = nil,
        plays: String? = nil,
        available: Bool = true,
        context: PlayContext? = nil,
        subtitle: String? = nil,
        entryId: String? = nil
    ) {
        self.id = id; self.title = title; self.artists = artists; self.album = album
        self.durationMs = durationMs; self.artwork = artwork; self.kind = kind
        self.explicit = explicit; self.trackNumber = trackNumber; self.year = year
        self.plays = plays; self.available = available
        self.context = context; self.subtitle = subtitle; self.entryId = entryId
    }

    public var artistLine: String { artists.map(\.name).joined(separator: ", ") }
    public var durationSeconds: Double { Double(durationMs ?? 0) / 1000.0 }
}
