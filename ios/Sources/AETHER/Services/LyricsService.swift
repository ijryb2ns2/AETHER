// LyricsService.swift — lyrics on the Now Playing sheet, over AETHERCore's lyrics stack.
// A chain of the libraries AETHER asks (LRCLIB and the timed-lyric libraries), the repository's
// cache and consent gate, and one published document for the view. Only called after the
// listener turns Timed Lyrics on in Settings (aether.settings.timedLyrics); song details go out
// only then. GPL-3.0 — AETHER.

import Combine
import Foundation

struct LyricsDocument {
    let lyrics: Lyrics
    let credit: LyricsAttribution?

    var syncedLines: [SyncedLine] {
        if case .synced(let lines, _) = lyrics { return lines }
        return []
    }
    var plainLines: [String] {
        if case .plain(let lines) = lyrics { return lines }
        return []
    }
    var instrumental: Bool { if case .instrumental = lyrics { return true } else { return false } }
    var isEstimated: Bool { if case .synced(_, let estimated) = lyrics { return estimated } else { return false } }
    var provider: String { credit?.name ?? "Lyrics" }
}

@MainActor
final class LyricsService: ObservableObject {
    @Published private(set) var document: LyricsDocument?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var needsConsent = false
    @Published private(set) var isRateLimited = false

    private static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("lyrics", isDirectory: true)
    }()

    private let repository: LyricsRepository
    private var loadedKey: String?

    init() {
        let http = URLSessionLyricsHttp(userAgent: "AETHER iOS lyrics client")
        let providers: [any LyricsProvider] = [
            LrclibProvider(http: http),
            LrcRed(http: http),
            BiniLyrics(http: http),
            BetterLyrics(http: http),
            LyricsPlus(http: http),
            Unison(http: http),
            KuGou(http: http)
        ]
        let chain = LyricsChain(libraries: { providers })
        repository = LyricsRepository(provider: chain, cache: FileLyricsCache(directory: Self.cacheDirectory),
                                      consent: { UserDefaults.standard.bool(forKey: LyricsService.timedLyricsKey) })
    }

    static let timedLyricsKey = "aether.settings.timedLyrics"
    static let lyricsStyleKey = "aether.settings.lyricsStyle"

    func load(track: Track) async {
        let key = track.id.value
        guard loadedKey != key else { return }
        loadedKey = key
        isLoading = true
        errorMessage = nil
        needsConsent = false
        isRateLimited = false
        let request = LyricsRequest(key: key, title: track.title, artist: track.artistLine,
                                    album: track.album?.title, durationMs: track.durationMs)
        let result = await repository.lyrics(request)
        guard !Task.isCancelled else {
            if loadedKey == key { loadedKey = nil }
            return
        }
        isLoading = false
        switch result {
        case .found(let lyrics, let credit):
            document = LyricsDocument(lyrics: lyrics, credit: credit)
        case .notFound:
            document = nil
            errorMessage = "No lyrics were found for this recording."
        case .needsConsent:
            document = nil
            needsConsent = true
            errorMessage = "Turn on Timed Lyrics in Settings to look up lyrics. Track details are sent to the lyrics providers only when this setting is enabled."
        case .offline:
            document = nil
            errorMessage = "You're offline. Connect to look up lyrics."
        case .failed:
            document = nil
            errorMessage = "The lyrics providers couldn't be reached. Try again."
        case .rateLimited(let retryInMs):
            document = nil
            isRateLimited = true
            let seconds = max(1, Int((retryInMs + 999) / 1000))
            errorMessage = "The lyrics provider asked AETHER to slow down. Try again in \(seconds) s."
        }
    }

    /// Ask again for `track`, past the in-memory key (the repository's cache still answers
    /// within its TTL; a miss is retried after the repository's miss TTL).
    func reload(track: Track) async {
        loadedKey = nil
        await load(track: track)
    }
}
