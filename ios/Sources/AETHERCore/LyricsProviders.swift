// LyricsProviders.swift — AETHERCore
// Where lyrics come from: LRCLIB (core/lyrics LrclibProvider.kt), the other libraries — lrc.red,
// BiniLyrics, BetterLyrics, LyricsPlus, Unison, KuGou (Libraries.kt) — and the chain that asks them
// all at once and keeps the best answer (LyricsChain.kt). Each is asked by the song's details only;
// none needs an account, a key or another app's token.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import Foundation

// MARK: - URL encoding

enum LyricsEnc {
    /// URLEncoder.encode(s, "UTF-8"): unreserved characters stay, a space becomes "+".
    static func encode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-*_")
        return s.trimmingCharacters(in: .whitespaces)
            .addingPercentEncoding(withAllowedCharacters: allowed)?
            .replacingOccurrences(of: "%20", with: "+") ?? s
    }
}

private extension LyricsHttp {
    /// An error is offline only when the host couldn't be reached; a failure part way is a failure,
    /// so a library that is merely slow doesn't veto a "not found" verdict from the others.
    func replyOrThrow(_ url: String) async throws -> LyricsReply {
        do {
            return try await reply(url)
        } catch let error as LyricsHTTPError {
            if error.offline { throw UnknownHostError() }
            throw LyricsHTTPFailure()
        }
    }
    func checked(_ url: String) async throws -> LyricsReply {
        do {
            return try await reply(url)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as LyricsHTTPError {
            if error.offline { throw UnknownHostError() }
            return LyricsReply(code: -1, body: "", retryAfterSeconds: nil)
        } catch {
            return LyricsReply(code: -1, body: "", retryAfterSeconds: nil)
        }
    }
}

struct UnknownHostError: Error {}
struct LyricsHTTPFailure: Error {}
struct LyricsRateLimitError: Error { let waitMs: Int64 }

// MARK: - LRCLIB

/// LRCLIB (lrclib.net): a free, open, community-built lyrics database with synced (LRC) and plain
/// lyrics, no key and no account.
public final class LrclibProvider: LyricsProvider, @unchecked Sendable {
    public let id = "lrclib"
    public let attribution = LyricsAttribution("LRCLIB", "https://lrclib.net")

    public static let minIntervalMs: Int64 = 1_000
    public static let firstBackoffMs: Int64 = 30_000
    public static let maxBackoffMs: Int64 = 10 * 60_000
    public static let minBackoffMs: Int64 = 5_000

    private let http: any LyricsHttp
    private let base: String
    private let now: @Sendable () -> Int64
    private let gate = AsyncGate()
    private var blockedUntil = Int64.min
    private var refusals = 0
    private var lastAsked = Int64.min

    /// `now` is a monotonic clock in milliseconds.
    public init(http: any LyricsHttp, base: String = "https://lrclib.net",
                now: @escaping @Sendable () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) }) {
        self.http = http
        self.base = base
        self.now = now
    }

    struct Record {
        var trackName: String?
        var artistName: String?
        var albumName: String?
        var duration: Double?
        var instrumental = false
        var plainLyrics: String?
        var syncedLyrics: String?
        var lyricsfile: String?

        var hasWords: Bool {
            !(syncedLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !(plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var isSynced: Bool {
            LrcParser.parse(syncedLyrics).count > 0 || !(lyricsfile ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var candidate: LyricsMatcher.Candidate {
            LyricsMatcher.Candidate(title: trackName ?? "", artist: artistName ?? "", album: albumName,
                                    durationMs: duration.map { Int64($0 * 1000) })
        }
        init(json: [String: Any]) {
            trackName = YTJson.str(json["trackName"])
            artistName = YTJson.str(json["artistName"])
            albumName = YTJson.str(json["albumName"])
            duration = (json["duration"] as? NSNumber)?.doubleValue
            instrumental = (json["instrumental"] as? Bool) ?? (YTJson.str(json["instrumental"]) == "true")
            plainLyrics = YTJson.str(json["plainLyrics"])
            syncedLyrics = YTJson.str(json["syncedLyrics"])
            lyricsfile = YTJson.str(json["lyricsfile"])
        }
    }

    private enum Fetched {
        case records([Record])
        case notFound
        case problem(ProviderAnswer)
    }

    public func lookup(_ request: LyricsRequest) async -> ProviderAnswer {
        if request.title.trimmingCharacters(in: .whitespaces).isEmpty
            || request.artist.trimmingCharacters(in: .whitespaces).isEmpty { return .notFound }
        let exact = await fetch(getUrl(request)) { body in
            guard let obj = YTJson.parse(body) as? [String: Any] else { return nil }
            return [Record(json: obj)]
        }
        var plainExact: Record?
        switch exact {
        case .records(let records):
            if let record = records.first, LyricsMatcher.matches(request, record.candidate) {
                if record.instrumental || record.isSynced { return answer(record) }
                plainExact = record
            }
        case .notFound:
            break
        case .problem(let answer):
            return answer
        }
        let search = await fetch(searchUrl(request)) { body in
            guard let array = YTJson.parse(body) as? [Any] else { return nil }
            return array.compactMap { $0 as? [String: Any] }.map(Record.init(json:))
        }
        switch search {
        case .records(let records):
            let usable = records.filter { $0.hasWords || $0.instrumental }
            let best = LyricsMatcher.best(request, usable.filter(\.isSynced)) { $0.candidate }
                ?? plainExact
                ?? LyricsMatcher.best(request, usable) { $0.candidate }
            if let best { return answer(best) }
            return .notFound
        case .notFound:
            if let plainExact { return answer(plainExact) }
            return .notFound
        case .problem(let problem):
            if let plainExact { return answer(plainExact) }
            return problem
        }
    }

    private func answer(_ record: Record) -> ProviderAnswer {
        if record.instrumental { return .found(.instrumental, credit: nil) }
        let file = LyricsFile.parse(record.lyricsfile)
        if let synced = LrcParser.synced(record.syncedLyrics), case .synced(let lines, _) = synced {
            return .found(.synced(LyricsFile.enrich(lines, file), estimated: false), credit: nil)
        }
        if file.contains(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return .found(.synced(file, estimated: false), credit: nil)
        }
        if let plain = LrcParser.plain(record.plainLyrics) { return .found(plain, credit: nil) }
        return .notFound
    }

    private func fetch(_ url: String, decode: @escaping @Sendable (String) -> [Record]?) async -> Fetched {
        let gated = await gate.withLock { [self] () async -> Fetched in
            let t = now()
            if t < blockedUntil {
                return Fetched.problem(.rateLimited(retryInMs: blockedUntil - t))
            }
            if lastAsked != Int64.min {
                let wait = lastAsked + Self.minIntervalMs - t
                if wait > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
                }
            }
            lastAsked = now()
            do {
                let reply = try await http.replyOrThrow(url)
                if reply.code == 429 {
                    let asked = reply.retryAfterSeconds.flatMap { $0 > 0 ? $0 * 1000 : nil }
                    let backoff = min(Self.firstBackoffMs << Int64(min(refusals, 5)), Self.maxBackoffMs)
                    let wait = min(max(asked ?? backoff, Self.minBackoffMs), Self.maxBackoffMs)
                    refusals += 1
                    blockedUntil = now() + wait
                    return Fetched.problem(.rateLimited(retryInMs: wait))
                }
                refusals = 0
                switch reply.code {
                case 200...299:
                    guard let records = decode(reply.body) else { return Fetched.problem(.failed) }
                    return Fetched.records(records)
                case 404:
                    return Fetched.notFound
                default:
                    return Fetched.problem(.failed)
                }
            } catch is CancellationError {
                return Fetched.problem(.failed)
            } catch is UnknownHostError {
                return Fetched.problem(.offline)
            } catch {
                return Fetched.problem(.failed)
            }
        }
        return gated
    }

    private func getUrl(_ r: LyricsRequest) -> String {
        var url = "\(base)/api/get?track_name=\(LyricsEnc.encode(r.title))&artist_name=\(LyricsEnc.encode(r.artist))"
        if let album = r.album, !album.trimmingCharacters(in: .whitespaces).isEmpty {
            url += "&album_name=\(LyricsEnc.encode(album))"
        }
        if let duration = r.durationMs, duration > 0 {
            url += "&duration=\((duration + 500) / 1000)"
        }
        return url
    }
    private func searchUrl(_ r: LyricsRequest) -> String {
        "\(base)/api/search?track_name=\(LyricsEnc.encode(r.title))&artist_name=\(LyricsEnc.encode(r.artist))"
    }
}

// MARK: - Libraries

/// A library asked over HTTP: a 200's body; a 404 as "it hasn't the song", and so a 401 or 403;
/// anything else a failure; 429 a rate limit.
open class LyricsLibrary: LyricsProvider, @unchecked Sendable {
    public let http: any LyricsHttp
    /// Whether it can time words, not only lines: what it's asked first for.
    public var timesWords: Bool { false }
    public var providerId: String { "" }
    public var providerAttribution: LyricsAttribution { LyricsAttribution("", "") }
    public var id: String { providerId }
    public var attribution: LyricsAttribution { providerAttribution }

    public init(http: any LyricsHttp) { self.http = http }

    /// The body, or nil for a 404 (or 204/401/403); throws for a failure or a rate limit.
    public func fetch(_ url: String) async throws -> String? {
        let reply = try await http.replyOrThrow(url)
        switch reply.code {
        case 200...299: return reply.body
        case 404, 204, 401, 403: return nil
        case 429: throw LyricsRateLimitError(waitMs: reply.retryAfterSeconds.map { $0 * 1000 } ?? 60_000)
        default: throw LyricsHTTPFailure()
        }
    }

    open func find(_ request: LyricsRequest) async throws -> Lyrics? { nil }

    public func lookup(_ request: LyricsRequest) async -> ProviderAnswer {
        if request.title.trimmingCharacters(in: .whitespaces).isEmpty
            || request.artist.trimmingCharacters(in: .whitespaces).isEmpty { return .notFound }
        do {
            if let lyrics = try await find(request) { return .found(lyrics, credit: attribution) }
            return .notFound
        } catch is CancellationError {
            return .failed
        } catch is UnknownHostError {
            return .offline
        } catch let rate as LyricsRateLimitError {
            return .rateLimited(retryInMs: rate.waitMs)
        } catch {
            return .failed
        }
    }

    func seconds(_ request: LyricsRequest) -> Int64? {
        request.durationMs.flatMap { $0 > 0 ? ($0 + 500) / 1000 : nil }
    }
}

/// lrc.red: Apple Music's TTML filed by ISRC, a document per recording; searched by name otherwise.
public final class LrcRed: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "lrcred" }
    override public var providerAttribution: LyricsAttribution { LyricsAttribution("lrc.red", "https://lrc.red") }
    override public var timesWords: Bool { true }
    private static let isrc = try! NSRegularExpression(pattern: #"^[A-Z]{2}[A-Z0-9]{3}\d{7}$"#)

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        if let url = document(request.isrc), let body = try await fetch(url) {
            let lines = Ttml.parse(body)
            if !lines.isEmpty { return .synced(lines, estimated: false) }
        }
        guard let body = try await fetch("https://lrc.red/search.json?q=\(LyricsEnc.encode("\(request.title) \(request.artist)"))") else { return nil }
        let hits = (YTJson.parse(body) as? [String: Any])?["hits"] as? [Any] ?? []
        let hitCandidates = hits.compactMap { $0 as? [String: Any] }.filter { document(YTJson.str($0["isrc"])) != nil }
        guard let hit = LyricsMatcher.best(request, hitCandidates, describe: { h in
            LyricsMatcher.Candidate(title: (YTJson.str(h["title"]) ?? "").trimmingCharacters(in: .whitespaces),
                                    artist: (YTJson.str(h["artist"]) ?? "").trimmingCharacters(in: .whitespaces),
                                    album: YTJson.str(h["album"]),
                                    durationMs: (h["duration"] as? NSNumber).map { Int64($0.doubleValue * 1000) })
        }), let url = document(YTJson.str(hit["isrc"])), let ttml = try await fetch(url) else { return nil }
        let lines = Ttml.parse(ttml)
        return lines.isEmpty ? nil : .synced(lines, estimated: false)
    }

    private func document(_ isrc: String?) -> String? {
        guard let code = isrc?.trimmingCharacters(in: .whitespaces).uppercased() else { return nil }
        let ns = code as NSString
        guard Self.isrc.firstMatch(in: code, range: NSRange(location: 0, length: ns.length)) != nil else { return nil }
        return "https://lrc.red/s/\(code).ttml"
    }
}

/// BiniLyrics: the same Apple timings, found by the recording; its search names the document.
public final class BiniLyrics: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "bini" }
    override public var providerAttribution: LyricsAttribution { LyricsAttribution("BiniLyrics", "https://github.com/binimum") }
    override public var timesWords: Bool { true }

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        let query: String
        if let isrc = request.isrc {
            query = "isrc=\(LyricsEnc.encode(isrc))"
        } else {
            var q = "track=\(LyricsEnc.encode(request.title))&artist=\(LyricsEnc.encode(request.artist))"
            if let album = request.album, !album.trimmingCharacters(in: .whitespaces).isEmpty {
                q += "&album=\(LyricsEnc.encode(album))"
            }
            if let seconds = seconds(request) { q += "&duration=\(seconds)" }
            query = q
        }
        guard let body = try await fetch("https://lyrics-api.binimum.org/?\(query)") else { return nil }
        let results = ((YTJson.parse(body) as? [String: Any])?["results"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        let hit: [String: Any]?
        if request.isrc != nil {
            hit = results.first
        } else {
            hit = LyricsMatcher.best(request, results, describe: { r in
                LyricsMatcher.Candidate(title: (YTJson.str(r["track_name"]) ?? "").trimmingCharacters(in: .whitespaces),
                                        artist: (YTJson.str(r["artist_name"]) ?? "").trimmingCharacters(in: .whitespaces),
                                        album: YTJson.str(r["album_name"]),
                                        durationMs: (r["duration"] as? NSNumber).map { Int64($0.doubleValue * 1000) })
            })
        }
        guard let url = hit.flatMap({ YTJson.str($0["lyricsUrl"]) }), url.hasPrefix("https://"),
              let ttml = try await fetch(url) else { return nil }
        let lines = Ttml.parse(ttml)
        return lines.isEmpty ? nil : .synced(lines, estimated: false)
    }
}

/// BetterLyrics: the backend of the YouTube Music extension of that name; Apple's TTML for a song's
/// title, artist and length. (Asked with an album too, it refuses.)
public final class BetterLyrics: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "betterlyrics" }
    override public var providerAttribution: LyricsAttribution {
        LyricsAttribution("BetterLyrics", "https://github.com/better-lyrics/better-lyrics")
    }
    override public var timesWords: Bool { true }

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        var url = "https://lyrics-api.boidu.dev/getLyrics?s=\(LyricsEnc.encode(request.title))&a=\(LyricsEnc.encode(request.artist))"
        if let seconds = seconds(request) { url += "&d=\(seconds)" }
        guard let body = try await fetch(url) else { return nil }
        return ProviderText.parse(body)
    }
}

/// LyricsPlus (YouLyPlus): syllable timings from several catalogues, on community mirrors; the first that has the song.
public final class LyricsPlus: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "lyricsplus" }
    override public var providerAttribution: LyricsAttribution {
        LyricsAttribution("LyricsPlus", "https://github.com/ibratabian17/YouLyPlus")
    }
    override public var timesWords: Bool { true }
    private static let mirrors = [
        "https://lyricsplus.prjktla.my.id",
        "https://lyricsplus.atomix.one",
        "https://lyricsplus.binimum.org",
        "https://lyricsplus.prjktla.workers.dev"
    ]
    private var lastGood: String?
    private let lock = NSLock()

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        let good: String? = lock.withLock { lastGood }
        let hosts: [String]
        if let good {
            hosts = [good] + Self.mirrors.filter { $0 != good }
        } else {
            hosts = Self.mirrors
        }
        var failure: Error?
        for host in hosts.prefix(3) {
            var url = "\(host)/v2/lyrics/get?title=\(LyricsEnc.encode(request.title))&artist=\(LyricsEnc.encode(request.artist))"
            if let seconds = seconds(request) { url += "&duration=\(seconds)" }
            if let album = request.album, !album.trimmingCharacters(in: .whitespaces).isEmpty { url += "&album=\(LyricsEnc.encode(album))" }
            if let isrc = request.isrc { url += "&isrc=\(LyricsEnc.encode(isrc))" }
            let body: String?
            do {
                body = try await fetch(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = error
                continue
            }
            guard let body, let root = YTJson.parse(body) else { continue }
            let lines = parse(root)
            if !lines.isEmpty {
                lock.withLock { lastGood = host }
                return .synced(lines, estimated: false)
            }
        }
        if let failure { throw failure }
        return nil
    }

    func parse(_ root: Any) -> [SyncedLine] {
        var agents: [String: String] = [:]
        if let meta = (root as? [String: Any])?["metadata"] as? [String: Any],
           let agentObjects = meta["agents"] as? [String: Any] {
            for (id, value) in agentObjects {
                guard let agent = value as? [String: Any], let type = YTJson.str(agent["type"]) else { continue }
                agents[YTJson.str(agent["alias"]) ?? id] = type
            }
        }
        let lyricLines = ((root as? [String: Any])?["lyrics"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        var sung: [(SyncedLine, String?)] = []
        for line in lyricLines {
            guard let startNumber = line["time"] as? NSNumber else { continue }
            let start = Int64(startNumber.doubleValue)
            let runs: [Run] = (line["syllabus"] as? [Any] ?? []).compactMap { s in
                guard let obj = s as? [String: Any], let text = YTJson.str(obj["text"]),
                      let tNumber = obj["time"] as? NSNumber else { return nil }
                let t = Int64(tNumber.doubleValue)
                let duration = (obj["duration"] as? NSNumber).map { Int64($0.doubleValue) } ?? 0
                return Run(startMs: t, endMs: t + duration, raw: text)
            }
            let words = Runs.words(runs, spacingIsExplicit: true)
            let text = YTJson.str(line["text"])?.trimmingCharacters(in: .whitespaces)
            let built: SyncedLine?
            if !words.isEmpty {
                built = SyncedLine(startMs: min(start, words[0].startMs), text: words.map(\.text).joined(separator: " "),
                                   endMs: words.last?.endMs, words: words)
            } else if let text, !text.isEmpty {
                let duration = (line["duration"] as? NSNumber).map { Int64($0.doubleValue) }
                built = SyncedLine(startMs: start, text: text,
                                   endMs: duration.flatMap { $0 > 0 ? start + $0 : nil })
            } else {
                built = nil
            }
            let singer = YTJson.str(YTJson.at(line, "element", "singer"))
            if let built { sung.append((built, singer)) }
        }
        sung.sort { $0.0.startMs < $1.0.startMs }
        let sides = Voices.sides(sung.map { $0.1 }, agents)
        let marked = sung.enumerated().map { i, item in item.0.with(opposite: sides[i]) }
        return LrcParser.withGaps(marked)
    }
}

/// Unison: lyrics contributed by listeners, word-timed, line-timed or plain, voted on.
public final class Unison: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "unison" }
    override public var providerAttribution: LyricsAttribution { LyricsAttribution("Unison", "https://unison.boidu.dev") }
    override public var timesWords: Bool { true }

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        var url = "https://unison.boidu.dev/lyrics?song=\(LyricsEnc.encode(request.title))&artist=\(LyricsEnc.encode(request.artist))"
        if let album = request.album, !album.trimmingCharacters(in: .whitespaces).isEmpty { url += "&album=\(LyricsEnc.encode(album))" }
        if let seconds = seconds(request) { url += "&duration=\(seconds)" }
        guard let body = try await fetch(url), let root = YTJson.parse(body) as? [String: Any] else { return nil }
        let success = (root["success"] as? Bool) ?? (YTJson.str(root["success"]) == "true")
        guard success else { return nil }
        guard let data = root["data"] as? [String: Any] else { return nil }
        let song = YTJson.str(data["song"])
        let artist = YTJson.str(data["artist"])
        if let song, let artist,
           !LyricsMatcher.matches(request, LyricsMatcher.Candidate(title: song, artist: artist, album: YTJson.str(data["album"]), durationMs: nil)) {
            return nil
        }
        guard let text = YTJson.str(data["lyrics"]) else { return nil }
        let format = YTJson.str(data["format"])?.lowercased()
        if format == "ttml" {
            let lines = Ttml.parse(text)
            return lines.isEmpty ? nil : .synced(lines, estimated: false)
        }
        if YTJson.str(data["syncType"])?.lowercased() == "plain" { return LrcParser.plain(text) }
        return LrcParser.synced(text)
    }
}

/// KuGou: lines in time, strongest outside the English-speaking catalogue. Every answer it gives
/// is held to the song: its title, artist and length must agree.
public final class KuGou: LyricsLibrary, @unchecked Sendable {
    override public var providerId: String { "kugou" }
    override public var providerAttribution: LyricsAttribution { LyricsAttribution("KuGou", "https://www.kugou.com") }
    override public var timesWords: Bool { false }
    private static let toleranceS = 8
    private static let stamp = try! NSRegularExpression(pattern: #"\[\d{2}:\d{2}\.\d{2,3}]"#)
    private static let stamped = try! NSRegularExpression(pattern: #"^\[\d{2}:\d{2}\.\d{2,3}].*$"#)
    private static let credit = try! NSRegularExpression(pattern: #".+][^\[]+[:：].+"#)
    private static let instrumentalPattern = try! NSRegularExpression(pattern: #"纯音乐.*欣赏"#)

    override public func find(_ request: LyricsRequest) async throws -> Lyrics? {
        let keyword = LyricsEnc.encode("\(unbracketed(request.title)) - \(unbracketed(request.artist))")
        let seconds = Int(seconds(request) ?? -1)
        let songs = try await fetch("https://mobileservice.kugou.com/api/v3/search/song?version=9108&plat=0&pagesize=8&showtype=0&keyword=\(keyword)")
        var hashes: [String] = []
        if let songs, let root = YTJson.parse(songs) as? [String: Any] {
            let infos = (YTJson.at(root, "data", "info") as? [Any] ?? []).compactMap { $0 as? [String: Any] }
            let matched: [(String, Int)] = infos.compactMap { info in
                guard let hash = YTJson.str(info["hash"]) else { return nil }
                let length = (info["duration"] as? NSNumber).map { Int($0.doubleValue) } ?? -1
                if seconds > 0 && abs(length - seconds) > Self.toleranceS { return nil }
                if !isThisSong(request, YTJson.str(info["songname"]), YTJson.str(info["singername"]), YTJson.str(info["album_name"])) { return nil }
                return (hash, abs(length - seconds))
            }
            hashes = matched.sorted { $0.1 < $1.1 }.map(\.0)
        }
        var candidate: (String, String)?
        for hash in hashes.prefix(3) {
            if let first = try await candidates(request, query: "hash=\(LyricsEnc.encode(hash))", seconds: seconds).first {
                candidate = first
                break
            }
        }
        if candidate == nil {
            let query = "keyword=\(keyword)" + (seconds > 0 ? "&duration=\(seconds * 1000)" : "")
            candidate = try await candidates(request, query: query, seconds: seconds).first
        }
        guard let (id, accesskey) = candidate,
              let body = try await fetch("https://lyrics.kugou.com/download?fmt=lrc&charset=utf8&client=pc&ver=1&id=\(LyricsEnc.encode(id))&accesskey=\(LyricsEnc.encode(accesskey))"),
              let root = YTJson.parse(body) as? [String: Any],
              let content = YTJson.str(root["content"]),
              let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters),
              let lrc = String(data: data, encoding: .utf8) else { return nil }
        if instrumentalNotice(lrc) { return .instrumental }
        return LrcParser.synced(withoutCredits(lrc))
    }

    private func candidates(_ request: LyricsRequest, query: String, seconds: Int) async throws -> [(String, String)] {
        guard let body = try await fetch("https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&\(query)"),
              let root = YTJson.parse(body) as? [String: Any] else { return [] }
        let list = (root["candidates"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        return list.compactMap { c in
            guard let id = YTJson.str(c["id"]), let key = YTJson.str(c["accesskey"]) else { return nil }
            let lengthRaw = (c["duration"] as? NSNumber).map { Int64($0.doubleValue) }
            let length = lengthRaw.map { Int(($0 + 500) / 1000) }
            if seconds > 0, let length, length > 0, abs(length - seconds) > Self.toleranceS { return nil }
            if !isThisSong(request, YTJson.str(c["song"]), YTJson.str(c["singer"]), nil) { return nil }
            return (id, key)
        }
    }

    private func isThisSong(_ request: LyricsRequest, _ title: String?, _ artist: String?, _ album: String?) -> Bool {
        guard let title, !title.trimmingCharacters(in: .whitespaces).isEmpty,
              let artist, !artist.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let asked = request.with(durationMs: nil)
        if LyricsMatcher.matches(asked, LyricsMatcher.Candidate(title: title, artist: artist, album: album, durationMs: nil)) { return true }
        return sameHanName(request.artist, artist)
            && LyricsMatcher.matches(asked, LyricsMatcher.Candidate(title: title, artist: request.artist, album: album, durationMs: nil))
    }

    private func sameHanName(_ a: String, _ b: String) -> Bool {
        let strip: (String) -> String = { $0.trimmingCharacters(in: .whitespaces) }
        let ours = ArtistNames.split(a).map(strip).filter { allHan($0) }
        let theirs = ArtistNames.split(b).flatMap { name in
            name.components(separatedBy: CharacterSet(charactersIn: "(（)）")).map(strip)
        }.filter { allHan($0) }
        for x in ours {
            for y in theirs where x.count == y.count && x.count >= 2 {
                let same = zip(x, y).filter { $0 == $1 }.count
                if same * 2 >= x.count { return true }
            }
        }
        return false
    }

    private func allHan(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy(Scripts.han)
    }

    private func unbracketed(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: #"[(（].*?[)）]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty ? text : stripped
    }

    /// KuGou's files open and close with credits (lyricist, composer) on real stamps: cut, from the ends only.
    private func withoutCredits(_ lrc: String) -> String {
        let lines = lrc.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { line in
            let ns = line as NSString
            return Self.stamped.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
        }
        if lines.isEmpty { return "" }
        // The last credit line among the first thirty-one, cut with everything above it.
        var head = 0
        for i in 0...min(30, lines.count - 1) where isCreditLine(lines[i]) { head = i + 1 }
        let body = Array(lines.dropFirst(head))
        // The nearest credit line counting back from the end, cut with the lines under it.
        var tail = 0
        if !body.isEmpty {
            for k in 0...min(30, body.count - 1) where isCreditLine(body[body.count - 1 - k]) {
                tail = k + 1
                break
            }
        }
        return body.dropLast(tail).joined(separator: "\n")
    }

    private func isCreditLine(_ line: String) -> Bool {
        let ns = line as NSString
        return Self.credit.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
    }

    /// "纯音乐，请欣赏" ("pure music, please enjoy"): its way of saying there are no words.
    private func instrumentalNotice(_ lrc: String) -> Bool {
        let lines = lrc.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let s = String(line)
            let ns = s as NSString
            let stripped = Self.stamp.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            return stripped.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        return !lines.isEmpty && lines.allSatisfy { line in
            let ns = line as NSString
            return Self.instrumentalPattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
        }
    }
}

// MARK: - Chain

/// Several libraries asked as one, BitChord's way: all of them at once, and the best answer kept.
/// Words timed word by word beat words timed by the line, which beat plain words.
public final class LyricsChain: LyricsProvider, @unchecked Sendable {
    public let id = "libraries"
    public let attribution = LyricsAttribution("Lyrics libraries", "")

    private let libraries: @Sendable () -> [any LyricsProvider]
    private let budgetMs: Int64

    private static let rankWords = 0
    private static let rankLines = 1
    private static let rankInstrumental = 2
    private static let rankPlain = 3
    private static let overrunMs: Int64 = 8_000

    public init(libraries: @escaping @Sendable () -> [any LyricsProvider], budgetMs: Int64 = 7_000) {
        self.libraries = libraries
        self.budgetMs = budgetMs
    }

    private struct Kept {
        let index: Int
        let rank: Int
        let answer: ProviderAnswer
    }

    public func lookup(_ request: LyricsRequest) async -> ProviderAnswer {
        let asked = libraries()
        if asked.isEmpty { return .notFound }
        let answers = Answers(count: asked.count)
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(budgetMs) * 1_000_000
        return await withTaskGroup(of: (Int, ProviderAnswer)?.self) { group -> ProviderAnswer in
            for (i, provider) in asked.enumerated() {
                group.addTask {
                    let answer = await Self.safeLookup(provider, request)
                    return (i, answer)
                }
            }
            // The wait is raced against the clock by a task of its own, which reports no answer
            // when the budget is gone: no provider can hold the chain past its deadline.
            group.addTask {
                let now = DispatchTime.now().uptimeNanoseconds
                if deadline > now { try? await Task.sleep(nanoseconds: deadline - now) }
                return nil
            }
            var best: Kept?
            var waitedOut = false
            // Take answers as they arrive, but never wait past the budget: after that, whatever is
            // in hand is the answer (the remaining tasks are cancelled).
            while let item = await group.next() {
                guard let (index, answer) = item else { waitedOut = true; break }
                answers.set(index, answer)
                if case .found(let lyrics, let credit) = answer, fits(lyrics, request) {
                    let kept = Kept(index: index, rank: rank(lyrics),
                                    answer: .found(lyrics, credit: credit ?? asked[index].attribution))
                    if best == nil || better(kept, best!) { best = kept }
                }
                if let holding = best {
                    // Done once nothing still out could beat what's in hand.
                    let remaining = asked.enumerated().filter { !answers.has($0.offset) }
                    if !remaining.contains(where: { couldBeat($0.element, index: $0.offset, best: holding) }) {
                        group.cancelAll()
                        return holding.answer
                    }
                }
                // Every provider has answered: nothing else is coming, so the clock can stop here.
                if asked.indices.allSatisfy({ answers.has($0) }) { break }
            }
            group.cancelAll()
            if let best { return best.answer }
            return waitedOut ? .failed : verdict(answers.list(count: asked.count))
        }
    }

    private static func safeLookup(_ provider: any LyricsProvider, _ request: LyricsRequest) async -> ProviderAnswer {
        if Task.isCancelled { return .failed }
        return await provider.lookup(request)
    }

    private func couldBeat(_ provider: any LyricsProvider, index: Int, best: Kept) -> Bool {
        let bestPossible: Int
        if let library = provider as? LyricsLibrary, !library.timesWords {
            bestPossible = Self.rankLines
        } else {
            bestPossible = Self.rankWords
        }
        return bestPossible < best.rank || (bestPossible == best.rank && index < best.index)
    }

    private func better(_ a: Kept, _ b: Kept) -> Bool {
        a.rank < b.rank || (a.rank == b.rank && a.index < b.index)
    }

    private func rank(_ lyrics: Lyrics) -> Int {
        switch lyrics {
        case .synced(let lines, _):
            return lines.contains { !$0.words.isEmpty } ? Self.rankWords : Self.rankLines
        case .instrumental: return Self.rankInstrumental
        case .plain: return Self.rankPlain
        }
    }

    /// Words timed for a longer edit (past the song's end by more than a few seconds) aren't this song's.
    private func fits(_ lyrics: Lyrics, _ request: LyricsRequest) -> Bool {
        guard let duration = request.durationMs, duration > 20_000 else { return true }
        guard case .synced(let lines, _) = lyrics else { return true }
        guard let last = lines.last(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty })?.startMs else { return true }
        return last <= duration + Self.overrunMs
    }

    private func verdict(_ answers: [ProviderAnswer?]) -> ProviderAnswer {
        let got = answers.compactMap { $0 }
        if got.contains(where: { if case .notFound = $0 { return true } else { return false } })
            && !got.contains(where: { if case .offline = $0 { return true } else { return false } }) {
            return .notFound
        }
        if !got.isEmpty && got.allSatisfy({ if case .offline = $0 { return true } else { return false } }) {
            return .offline
        }
        let limits = got.compactMap { answer -> Int64? in
            if case .rateLimited(let ms) = answer { return ms } else { return nil }
        }
        if !got.isEmpty && limits.count == got.count, let first = limits.min() {
            return .rateLimited(retryInMs: first)
        }
        return .failed
    }
}

private final class Answers: @unchecked Sendable {
    private var values: [ProviderAnswer?]
    private let lock = NSLock()
    init(count: Int) { values = Array(repeating: nil, count: count) }
    func set(_ index: Int, _ value: ProviderAnswer) { lock.withLock { values[index] = value } }
    func has(_ index: Int) -> Bool { lock.withLock { values[index] != nil } }
    func list(count: Int) -> [ProviderAnswer?] { lock.withLock { values } }
}

/// A tiny async mutual-exclusion gate (an actor over a queue of waiters).
actor AsyncGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T: Sendable>(_ body: () async -> T) async -> T {
        if busy {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        } else {
            busy = true
        }
        let result = await body()
        if waiters.isEmpty {
            busy = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
        return result
    }
}
