// LyricsService.swift — LRCLIB lookup, LRC parsing, and an on-device cache.
// Only called after the listener turns Timed Lyrics on in Settings.
// GPL-3.0 — AETHER.

import Combine
import Foundation

struct LyricsDocument: Codable {
    let lines: [TimedLyricLine]
    let plainLines: [String]
    let provider: String
    var isSynced: Bool { !lines.isEmpty }
}

@MainActor
final class LyricsService: ObservableObject {
    @Published private(set) var document: LyricsDocument?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let cacheKey = "aether.lyrics.lrclib.cache.v1"
    private let defaults = UserDefaults.standard

    func load(track: Track) async {
        let key = track.id.value
        if let cached = cachedDocument(for: key) {
            document = cached
            return
        }
        guard UserDefaults.standard.bool(forKey: "aether.settings.timedLyrics") else {
            document = nil
            errorMessage = "Turn on Timed Lyrics in Settings to look up lyrics. Track details are sent to the lyrics provider only when this setting is enabled."
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            var components = URLComponents(string: "https://lrclib.net/api/get")!
            components.queryItems = [
                URLQueryItem(name: "track_name", value: track.title),
                URLQueryItem(name: "artist_name", value: track.artistLine),
                URLQueryItem(name: "album_name", value: track.album?.title ?? ""),
                URLQueryItem(name: "duration", value: String(max(0, (track.durationMs ?? 0) / 1000)))
            ]
            guard let url = components.url else { throw LookupError.invalidURL }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            request.setValue("AETHER iOS lyrics client", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw LookupError.badResponse }
            guard http.statusCode != 404 else {
                errorMessage = "No matching lyrics were found."
                return
            }
            guard (200..<300).contains(http.statusCode) else { throw LookupError.http(http.statusCode) }
            let payload = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
            let synced = LrcLyricsParser.parse(payload.syncedLyrics ?? "")
            let plain = (payload.plainLyrics ?? "").components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !synced.isEmpty || !plain.isEmpty else {
                errorMessage = "The provider returned no readable lyrics."
                return
            }
            let result = LyricsDocument(lines: synced, plainLines: plain, provider: "LRCLIB")
            document = result
            cache(result, for: key)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cachedDocument(for key: String) -> LyricsDocument? {
        guard let all = defaults.data(forKey: cacheKey),
              let cache = try? JSONDecoder().decode([String: LyricsDocument].self, from: all) else { return nil }
        return cache[key]
    }

    private func cache(_ document: LyricsDocument, for key: String) {
        var all = (try? JSONDecoder().decode([String: LyricsDocument].self, from: defaults.data(forKey: cacheKey) ?? Data())) ?? [:]
        all[key] = document
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: cacheKey) }
    }

    private struct LRCLIBResponse: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        enum CodingKeys: String, CodingKey { case syncedLyrics, plainLyrics }
    }

    private enum LookupError: LocalizedError {
        case invalidURL, badResponse, http(Int)
        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Could not construct the lyrics request."
            case .badResponse: return "The lyrics provider returned an unreadable response."
            case .http(let code): return "Lyrics lookup failed (HTTP \(code))."
            }
        }
    }
}
