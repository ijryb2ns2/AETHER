// LyricsModel.swift — AETHERCore
// Lyrics, provider-independent (core/lyrics Lyrics.kt, LrclibProvider.kt's provider contract).
// Synced lyrics carry the moment each line is sung; plain lyrics never pretend to.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import Foundation

public struct LyricsSyllable: Hashable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let startChar: Int
    public let endChar: Int
    public init(startMs: Int64, endMs: Int64, startChar: Int, endChar: Int) {
        self.startMs = startMs; self.endMs = endMs; self.startChar = startChar; self.endChar = endChar
    }
}

public struct LyricsWord: Hashable, Sendable {
    public let startMs: Int64
    public let text: String
    public let endMs: Int64?
    public let syllables: [LyricsSyllable]
    public init(startMs: Int64, text: String, endMs: Int64? = nil, syllables: [LyricsSyllable] = []) {
        self.startMs = startMs; self.text = text; self.endMs = endMs; self.syllables = syllables
    }
}

/// One line of synced lyrics: sung from `startMs`. An empty `text` is a gap between lines.
public struct SyncedLine: Hashable, Sendable {
    public let startMs: Int64
    public let text: String
    public let endMs: Int64?
    public let words: [LyricsWord]
    public let opposite: Bool
    /// The line a second voice sings under this one. Held through `Backing` because a value type
    /// cannot contain itself; callers see the line itself, as the Android model's `VLine?` does.
    public var background: SyncedLine? { backing?.line }
    private let backing: Backing?

    public init(startMs: Int64, text: String, endMs: Int64? = nil, words: [LyricsWord] = [],
                background: SyncedLine? = nil, opposite: Bool = false) {
        self.startMs = startMs; self.text = text; self.endMs = endMs; self.words = words
        self.opposite = opposite; self.backing = background.map(Backing.init)
    }

    /// The reference that lets a line hold one of itself.
    private final class Backing: Hashable, @unchecked Sendable {
        let line: SyncedLine
        init(_ line: SyncedLine) { self.line = line }
        static func == (a: Backing, b: Backing) -> Bool { a.line == b.line }
        func hash(into hasher: inout Hasher) { hasher.combine(line) }
    }

    /// When the singing of this line stops, by its own times: its last word's end, or its own end.
    public var sungUntilMs: Int64? { words.last?.endMs ?? endMs }
    public func with(opposite: Bool) -> SyncedLine {
        SyncedLine(startMs: startMs, text: text, endMs: endMs, words: words, background: background, opposite: opposite)
    }
}

public enum Lyrics: Sendable {
    case synced([SyncedLine], estimated: Bool)
    case plain([String])
    case instrumental

    public var isSynced: Bool { if case .synced = self { return true } else { return false } }
    /// Whether the provider timed the words, not only the lines.
    public var wordTimed: Bool {
        if case .synced(let lines, let estimated) = self {
            return !estimated && lines.contains { !$0.words.isEmpty }
        }
        return false
    }
}

/// What AETHER knows about the song whose lyrics it wants — metadata only, never a provider's id.
public struct LyricsRequest: Hashable, Sendable {
    public let key: String
    public let title: String
    public let artist: String
    public let album: String?
    public let durationMs: Int64?
    public let isrc: String?
    public init(key: String, title: String, artist: String, album: String? = nil, durationMs: Int64? = nil, isrc: String? = nil) {
        self.key = key; self.title = title; self.artist = artist; self.album = album
        self.durationMs = durationMs; self.isrc = isrc
    }
    public func with(durationMs: Int64?) -> LyricsRequest {
        LyricsRequest(key: key, title: title, artist: artist, album: album, durationMs: durationMs, isrc: isrc)
    }
}

/// Who the words came from, for the small credit in Settings and on the lyrics screen's details.
public struct LyricsAttribution: Hashable, Sendable {
    public let name: String
    public let url: String
    public init(_ name: String, _ url: String) {
        self.name = name; self.url = url
    }
}

/// What a provider found for one request.
public enum ProviderAnswer: Sendable {
    case found(Lyrics, credit: LyricsAttribution?)
    case notFound
    case offline
    /// The service asked AETHER to slow down; nothing more is asked of it for `retryInMs`.
    case rateLimited(retryInMs: Int64)
    case failed
}

/// Somewhere lyrics come from. Replaceable: nothing outside the lyrics layer knows which one it is.
public protocol LyricsProvider: Sendable {
    var id: String { get }
    var attribution: LyricsAttribution { get }
    func lookup(_ request: LyricsRequest) async -> ProviderAnswer
}

public struct LyricsReply: Sendable {
    public let code: Int
    public let body: String
    public let retryAfterSeconds: Int64?
    public init(code: Int, body: String, retryAfterSeconds: Int64? = nil) {
        self.code = code; self.body = body; self.retryAfterSeconds = retryAfterSeconds
    }
}

public struct LyricsHTTPError: Error, Sendable {
    public let offline: Bool
    public init(offline: Bool) { self.offline = offline }
}

/// An HTTP GET, as a provider needs it. Tests answer with scripted responses.
public protocol LyricsHttp: Sendable {
    func reply(_ url: String) async throws -> LyricsReply
}

extension LyricsHttp {
    /// The status and body alone, for callers that don't read Retry-After.
    public func get(_ url: String) async throws -> (Int, String) {
        let reply = try await reply(url)
        return (reply.code, reply.body)
    }
}

/// URLSession GET: https only, short timeouts, no redirects, bounded answers, clear user agent.
public final class URLSessionLyricsHttp: LyricsHttp, @unchecked Sendable {
    private let userAgent: String
    private let session: URLSession

    public init(userAgent: String) {
        self.userAgent = userAgent
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 12
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirectLyricsDelegate(), delegateQueue: nil)
    }

    public func reply(_ url: String) async throws -> LyricsReply {
        guard url.hasPrefix("https://"), let target = URL(string: url) else {
            throw LyricsHTTPError(offline: false)
        }
        var request = URLRequest(url: target)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw LyricsHTTPError(offline: false) }
            let body = String(decoding: data.prefix(2 * 1024 * 1024), as: UTF8.self)
            let retryAfter = Self.retryAfterSeconds(http.value(forHTTPHeaderField: "Retry-After"))
            return LyricsReply(code: http.statusCode, body: body, retryAfterSeconds: retryAfter)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let offline: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed]
            throw LyricsHTTPError(offline: offline.contains(error.code))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as LyricsHTTPError {
            throw error
        } catch {
            throw LyricsHTTPError(offline: false)
        }
    }

    /// `Retry-After` as seconds, or as an HTTP date (seconds from now), or nil.
    static func retryAfterSeconds(_ value: String?) -> Int64? {
        guard let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
        if let n = Int64(v) { return max(0, n) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let at = formatter.date(from: v) else { return nil }
        return max(0, Int64(at.timeIntervalSinceNow))
    }
}

private final class NoRedirectLyricsDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The answer the screen shows.
public enum LyricsResult: Sendable {
    case found(Lyrics, LyricsAttribution)
    /// Nothing confident enough: better no lyrics than another song's.
    case notFound
    /// The listener hasn't agreed yet to send song details to the lyrics service.
    case needsConsent
    case offline
    case failed
    /// The service asked AETHER to slow down; it can be asked again in `retryInMs`.
    case rateLimited(retryInMs: Int64)
}

/// Which line is being sung, and when the next one starts.
public enum LyricsTiming {
    /// The index of the line sung at `positionMs`; -1 before the first line starts.
    public static func activeIndex(_ lines: [SyncedLine], _ positionMs: Int64) -> Int {
        var low = 0
        var high = lines.count - 1
        var found = -1
        while low <= high {
            let mid = (low + high) >> 1
            if lines[mid].startMs <= positionMs {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }
    public static func displayIndex(_ lines: [SyncedLine], _ positionMs: Int64) -> Int {
        lines.isEmpty ? -1 : max(activeIndex(lines, positionMs), 0)
    }
    public static func nextChangeMs(_ lines: [SyncedLine], _ positionMs: Int64) -> Int64? {
        let next = activeIndex(lines, positionMs) + 1
        return lines.indices.contains(next) ? lines[next].startMs : nil
    }
}
