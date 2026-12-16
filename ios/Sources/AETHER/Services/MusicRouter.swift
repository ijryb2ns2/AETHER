// MusicRouter.swift — AETHER (iOS)
// The stack of pages a tap opens: an album, a playlist, an artist. Pages push onto
// one another (an artist's album opens that album) and the last one closes back to
// whichever room was showing. Kept apart from the views so Listen, Library and
// Settings all open the same page the same way.
// GPL-3.0 — AETHER.

import Combine
import Foundation

/// One page, named by what it is and the source's own id for it.
enum MusicPage: Hashable, Identifiable {
    case album(id: String)
    case playlist(id: String)
    case artist(id: String)

    var id: String {
        switch self {
        case .album(let id): return "album:\(id)"
        case .playlist(let id): return "playlist:\(id)"
        case .artist(let id): return "artist:\(id)"
        }
    }

    /// The spaced capitals above the page's title.
    var kindLabel: String {
        switch self {
        case .album: return "Album"
        case .playlist: return "Playlist"
        case .artist: return "Artist"
        }
    }

    /// The page a shelf tile opens, when the tile is something the catalogue can open.
    /// Podcasts have no page yet, and return nil so the caller plays them as it always did.
    init?(_ collection: YouTubeMusicHomeItem.Collection) {
        switch collection {
        case .album(let id): self = .album(id: id)
        case .artist(let id): self = .artist(id: id)
        case .playlist(let id): self = .playlist(id: id)
        case .podcast: return nil
        }
    }
}

@MainActor
final class MusicRouter: ObservableObject {
    /// Empty means no page is open.
    @Published private(set) var stack: [MusicPage] = []

    var top: MusicPage? { stack.last }
    var isOpen: Bool { !stack.isEmpty }

    func open(_ page: MusicPage) {
        guard stack.last != page else { return }
        stack.append(page)
    }

    func back() {
        guard !stack.isEmpty else { return }
        stack.removeLast()
    }

    func close() {
        stack.removeAll()
    }
}
