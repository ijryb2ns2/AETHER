// MusicPages.swift — AETHER (iOS)
// What an album, playlist or artist page holds, shaped for the views the way
// YouTubePlaylistVideo is: plain value types over AETHERCore's domain pages.
// GPL-3.0 — AETHER.

import Foundation

/// One collection page's worth of things: an album or a playlist.
struct YouTubeCollectionPage: Identifiable {
    enum Kind: Hashable {
        case album
        case playlist
    }

    let kind: Kind
    let id: String
    let title: String
    /// The artist line of an album, or a playlist's author.
    let subtitle: String
    /// The service's own line — "9 songs • 43 minutes" on an album, a playlist's owner line.
    let details: String?
    let description: String?
    let artworkURL: URL?
    /// Whether the signed-in listener owns it, so its songs can be taken out again.
    let editable: Bool
    var tracks: [YouTubePlaylistVideo]
    /// How to get the rest of the songs, when the service sent only some of them.
    var next: PageToken?
}

/// One artist page: who they are, their top songs, and every shelf the service sent.
struct YouTubeArtistDetail: Identifiable {
    enum ShelfKind: Hashable { case songs, albums, playlists }

    let id: String
    let name: String
    let subtitle: String?
    let subscribers: String?
    let description: String?
    let artworkURL: URL?
    var topTracks: [YouTubePlaylistVideo]
    var shelves: [YouTubeMusicHomeShelf]
}

/// The answer of opening a page: either the page, or the sentence to show when it did not load.
enum MusicPageResult<Value> {
    case loaded(Value)
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    var message: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
