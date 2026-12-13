// FakeLibrary.swift — AETHERCore
// Hardcoded fake data for the UI-validation stage (Phase 2a).
// No network, no YouTube Music, no real audio. Titles/artists are invented.
// GPL-3.0 — AETHER (GHOSTxASR/AETHER).

import Foundation

public enum FakeLibrary {
    /// Bundled statue asset names (Assets.xcassets). Used as cover art in fake data.
    public static let statueAssets = ["statue-hera", "statue-zeus", "statue-apollo"]

    public static let tracks: [Track] = [
        Track(id: .of(source: "fake", key: "track-01"), title: "Black Glass",
              artists: [ArtistRef(name: "AETHER Ensemble")], album: AlbumRef(title: "Pure Black"),
              durationMs: 214_000, artwork: .single(url: "statue-hera", width: 600, height: 600),
              trackNumber: 1, year: 2026, plays: "1.2M"),
        Track(id: .of(source: "fake", key: "track-02"), title: "Halftone Hymn",
              artists: [ArtistRef(name: "The Dot Choir")], album: AlbumRef(title: "Pure Black"),
              durationMs: 187_000, artwork: .single(url: "statue-zeus", width: 600, height: 600),
              trackNumber: 2, year: 2026, plays: "980K"),
        Track(id: .of(source: "fake", key: "track-03"), title: "Dial at Midnight",
              artists: [ArtistRef(name: "Night Needle")], album: AlbumRef(title: "Instrument"),
              durationMs: 243_000, artwork: .single(url: "statue-apollo", width: 600, height: 600),
              trackNumber: 1, year: 2025, plays: "2.1M"),
        Track(id: .of(source: "fake", key: "track-04"), title: "Liquid Lens",
              artists: [ArtistRef(name: "AETHER Ensemble")], album: AlbumRef(title: "Instrument"),
              durationMs: 201_000, artwork: .single(url: "statue-hera", width: 600, height: 600),
              trackNumber: 2, year: 2025, plays: "760K"),
        Track(id: .of(source: "fake", key: "track-05"), title: "Statues Rearrange",
              artists: [ArtistRef(name: "Twelve Figures")], album: AlbumRef(title: "Antiquity"),
              durationMs: 268_000, artwork: .single(url: "statue-zeus", width: 600, height: 600),
              trackNumber: 1, year: 2026, plays: "1.8M"),
        Track(id: .of(source: "fake", key: "track-06"), title: "One Glass",
              artists: [ArtistRef(name: "Kyant Light")], album: AlbumRef(title: "Antiquity"),
              durationMs: 176_000, artwork: .single(url: "statue-apollo", width: 600, height: 600),
              trackNumber: 2, year: 2026, plays: "640K"),
        Track(id: .of(source: "fake", key: "track-07"), title: "Cover in Colour",
              artists: [ArtistRef(name: "Night Needle")], album: AlbumRef(title: "Instrument"),
              durationMs: 229_000, artwork: .single(url: "statue-hera", width: 600, height: 600),
              trackNumber: 3, year: 2025, plays: "1.1M"),
        Track(id: .of(source: "fake", key: "track-08"), title: "The Only Colour",
              artists: [ArtistRef(name: "The Dot Choir")], album: AlbumRef(title: "Pure Black"),
              durationMs: 195_000, artwork: .single(url: "statue-zeus", width: 600, height: 600),
              trackNumber: 3, year: 2026, plays: "890K"),
        Track(id: .of(source: "fake", key: "track-09"), title: "Spring, No Bounce",
              artists: [ArtistRef(name: "Fluid Motion")], album: AlbumRef(title: "Antiquity"),
              durationMs: 158_000, artwork: .single(url: "statue-apollo", width: 600, height: 600),
              trackNumber: 3, year: 2026, plays: "430K"),
        Track(id: .of(source: "fake", key: "track-10"), title: "Measured, Never Claimed",
              artists: [ArtistRef(name: "AETHER Ensemble")], album: AlbumRef(title: "Pure Black"),
              durationMs: 237_000, artwork: .single(url: "statue-hera", width: 600, height: 600),
              trackNumber: 4, year: 2026, plays: "1.5M"),
        Track(id: .of(source: "fake", key: "track-11"), title: "Bit-Perfect Silence",
              artists: [ArtistRef(name: "Night Needle")], album: AlbumRef(title: "Instrument"),
              durationMs: 204_000, artwork: .single(url: "statue-zeus", width: 600, height: 600),
              trackNumber: 4, year: 2025, plays: "720K"),
        Track(id: .of(source: "fake", key: "track-12"), title: "A Fine Watch",
              artists: [ArtistRef(name: "Twelve Figures")], album: AlbumRef(title: "Antiquity"),
              durationMs: 221_000, artwork: .single(url: "statue-apollo", width: 600, height: 600),
              trackNumber: 4, year: 2026, plays: "960K"),
    ]

    public struct Album: Hashable, Equatable, Sendable, Identifiable {
        public let title: String
        public let artist: String
        public let asset: String
        public var id: String { title }
        public init(title: String, artist: String, asset: String) {
            self.title = title; self.artist = artist; self.asset = asset
        }
    }

    public static let albums: [Album] = [
        Album(title: "Pure Black", artist: "AETHER Ensemble", asset: "statue-hera"),
        Album(title: "Instrument", artist: "Night Needle", asset: "statue-zeus"),
        Album(title: "Antiquity", artist: "Twelve Figures", asset: "statue-apollo"),
    ]

    public static func track(id: MediaId) -> Track? { tracks.first(where: { $0.id == id }) }
    public static func index(of id: MediaId) -> Int? { tracks.firstIndex(where: { $0.id == id }) }
}
