// ListeningStats.swift — AETHER (iOS)
// Android keeps listening statistics on the phone; so does this (no analytics, no network).
// The player counts a song when it starts and adds the seconds while it plays; Settings
// draws the totals. Everything stays in UserDefaults on this device.
// GPL-3.0 — AETHER.

import Combine
import Foundation

@MainActor
final class ListeningStats: ObservableObject {
    static let shared = ListeningStats()

    struct Tally: Codable, Hashable {
        var plays: Int = 0
        var seconds: Double = 0
    }

    /// A song, an artist: how often it was started and how long it played.
    @Published private(set) var tracks: [String: Tally] = [:]
    @Published private(set) var artists: [String: Tally] = [:]
    @Published private(set) var secondsToday: Double = 0
    @Published private(set) var songsToday: Int = 0

    private let key = "aether.stats.v1"
    private let defaults: UserDefaults
    private var today: String
    private var unsaved = 0.0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.today = Self.day()
        load()
    }

    // MARK: Counting

    /// A song has started: it counts once, whichever way it was started.
    func count(_ track: Track) {
        rolloverIfNeeded()
        var tally = tracks[track.id.value] ?? Tally()
        tally.plays += 1
        tracks[track.id.value] = tally
        songsToday += 1
        bumpArtist(track.artistLine, plays: 1, seconds: 0)
        save()
    }

    /// Playback moved on by `seconds` for `track`.
    func add(_ seconds: Double, to track: Track) {
        guard seconds > 0 else { return }
        rolloverIfNeeded()
        var tally = tracks[track.id.value] ?? Tally()
        tally.seconds += seconds
        tracks[track.id.value] = tally
        secondsToday += seconds
        bumpArtist(track.artistLine, plays: 0, seconds: seconds)
        unsaved += seconds
        // A song is a few minutes; saving every play keeps the file small and the app honest
        // about what it has counted if iOS kills it.
        if unsaved >= 15 {
            unsaved = 0
            save()
        }
    }

    private func bumpArtist(_ name: String, plays: Int, seconds: Double) {
        let key = name.isEmpty ? "Unknown artist" : name
        var tally = artists[key] ?? Tally()
        tally.plays += plays
        tally.seconds += seconds
        artists[key] = tally
    }

    // MARK: What the screen reads

    var songsPlayed: Int { tracks.values.reduce(0) { $0 + $1.plays } }
    var minutesListened: Int { Int((tracks.values.reduce(0) { $0 + $1.seconds }) / 60) }

    /// One artist and what was heard of them.
    struct ArtistHeard: Identifiable, Hashable {
        let name: String
        let tally: Tally
        var id: String { name }
    }

    /// The artists heard most, by time.
    func topArtists(_ limit: Int = 5) -> [ArtistHeard] {
        artists
            .filter { $0.value.seconds >= 1 }
            .sorted { $0.value.seconds > $1.value.seconds }
            .prefix(limit)
            .map { ArtistHeard(name: $0.key, tally: $0.value) }
    }

    func reset() {
        tracks = [:]
        artists = [:]
        secondsToday = 0
        songsToday = 0
        unsaved = 0
        save()
    }

    /// Writes what has been counted; called when the app leaves the screen.
    func flush() {
        unsaved = 0
        save()
    }

    // MARK: Storage

    private struct Stored: Codable {
        var tracks: [String: Tally]
        var artists: [String: Tally]
        var secondsToday: Double
        var songsToday: Int
        var day: String
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        tracks = stored.tracks
        artists = stored.artists
        secondsToday = stored.day == today ? stored.secondsToday : 0
        songsToday = stored.day == today ? stored.songsToday : 0
    }

    private func save() {
        let stored = Stored(tracks: tracks, artists: artists,
                            secondsToday: secondsToday, songsToday: songsToday, day: today)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: key)
    }

    /// A new day starts the today counters again, the totals stay.
    private func rolloverIfNeeded() {
        let now = Self.day()
        guard now != today else { return }
        today = now
        secondsToday = 0
        songsToday = 0
    }

    private static func day(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
