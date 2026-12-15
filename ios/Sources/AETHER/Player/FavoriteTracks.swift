// FavoriteTracks.swift — local favorites for the demo library.
// Favorites are stored on-device only; no account data leaves the iPad.
// GPL-3.0 — AETHER.

import Combine
import Foundation

@MainActor
final class FavoriteTracks: ObservableObject {
    @Published private(set) var ids: Set<String>
    private let key = "aether.favoriteTrackIDs"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: key) ?? []
        ids = Set(stored)
    }

    func contains(_ track: Track) -> Bool { ids.contains(track.id.value) }

    func toggle(_ track: Track) {
        if !ids.insert(track.id.value).inserted {
            ids.remove(track.id.value)
        }
        defaults.set(ids.sorted(), forKey: key)
    }
}
