// LyricsRepository.swift — AETHERCore
// Lyrics for the screens (core/lyrics LyricsRepository.kt): asks providers only with the listener's
// consent, remembers answers so a song's lyrics are fetched once, and never lets the UI near the
// network. Found lyrics are kept 30 days; "not found" 3 days; failures aren't kept at all.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import CryptoKit
import Foundation

public struct LyricsCacheEntry: Codable, Sendable {
    public let storedAt: Int64
    public let lyrics: Lyrics?
    public let credit: LyricsAttribution?

    public init(storedAt: Int64, lyrics: Lyrics?, credit: LyricsAttribution? = nil) {
        self.storedAt = storedAt; self.lyrics = lyrics; self.credit = credit
    }
}

public protocol LyricsCache: AnyObject, Sendable {
    func read(_ key: String) -> LyricsCacheEntry?
    func write(_ key: String, _ entry: LyricsCacheEntry)
    func clear()
}

public final class InMemoryLyricsCache: LyricsCache, @unchecked Sendable {
    private var map: [String: LyricsCacheEntry] = [:]
    private let lock = NSLock()
    public init() {}
    public func read(_ key: String) -> LyricsCacheEntry? { lock.withLock { map[key] } }
    public func write(_ key: String, _ entry: LyricsCacheEntry) { lock.withLock { map[key] = entry } }
    public func clear() { lock.withLock { map.removeAll() } }
}

extension LyricsAttribution: Codable {
    enum CodingKeys: String, CodingKey { case name, url }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        url = try c.decode(String.self, forKey: .url)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(url, forKey: .url)
    }
}

extension Lyrics: Codable {
    enum CodingKeys: String, CodingKey { case kind, lines, estimated }
    enum Kind: String, Codable { case synced, plain, instrumental }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `Lyrics` is an enum: the case is what is decoded, `lines` and `estimated` are its payload.
        switch try c.decode(Kind.self, forKey: .kind) {
        case .synced:
            self = .synced(try c.decode([SyncedLine].self, forKey: .lines),
                           estimated: try c.decodeIfPresent(Bool.self, forKey: .estimated) ?? false)
        case .plain:
            self = .plain(try c.decode([SyncedLine].self, forKey: .lines).map(\.text))
        case .instrumental:
            self = .instrumental
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .synced(let lines, let estimated):
            try c.encode(Kind.synced, forKey: .kind)
            try c.encode(lines, forKey: .lines)
            try c.encode(estimated, forKey: .estimated)
        case .plain(let lines):
            try c.encode(Kind.plain, forKey: .kind)
            try c.encode(lines.map { SyncedLine(startMs: 0, text: $0) }, forKey: .lines)
        case .instrumental:
            try c.encode(Kind.instrumental, forKey: .kind)
        }
    }
}

extension SyncedLine: Codable {
    enum CodingKeys: String, CodingKey { case startMs, text, endMs, words, background, opposite }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Built through the initialiser: `background` is handed in, not assigned to stored state.
        self.init(startMs: try c.decode(Int64.self, forKey: .startMs),
                  text: try c.decode(String.self, forKey: .text),
                  endMs: try c.decodeIfPresent(Int64.self, forKey: .endMs),
                  words: try c.decodeIfPresent([LyricsWord].self, forKey: .words) ?? [],
                  background: try c.decodeIfPresent(SyncedLine.self, forKey: .background),
                  opposite: try c.decodeIfPresent(Bool.self, forKey: .opposite) ?? false)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(startMs, forKey: .startMs)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(endMs, forKey: .endMs)
        try c.encode(words, forKey: .words)
        try c.encodeIfPresent(background, forKey: .background)
        if opposite { try c.encode(true, forKey: .opposite) }
    }
}

extension LyricsWord: Codable {
    enum CodingKeys: String, CodingKey { case startMs, text, endMs, syllables }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startMs = try c.decode(Int64.self, forKey: .startMs)
        text = try c.decode(String.self, forKey: .text)
        endMs = try c.decodeIfPresent(Int64.self, forKey: .endMs)
        syllables = try c.decodeIfPresent([LyricsSyllable].self, forKey: .syllables) ?? []
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(startMs, forKey: .startMs)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(endMs, forKey: .endMs)
        try c.encode(syllables, forKey: .syllables)
    }
}

extension LyricsSyllable: Codable {
    enum CodingKeys: String, CodingKey { case startMs, endMs, startChar, endChar }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startMs = try c.decode(Int64.self, forKey: .startMs)
        endMs = try c.decode(Int64.self, forKey: .endMs)
        startChar = try c.decode(Int.self, forKey: .startChar)
        endChar = try c.decode(Int.self, forKey: .endChar)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(startMs, forKey: .startMs)
        try c.encode(endMs, forKey: .endMs)
        try c.encode(startChar, forKey: .startChar)
        try c.encode(endChar, forKey: .endChar)
    }
}

/// Answers kept as small JSON files in a cache directory. At most `maxEntries` files; recently
/// used entries also stay in memory.
public final class FileLyricsCache: LyricsCache, @unchecked Sendable {
    private let directory: URL
    private let maxEntries: Int
    private var memory: [String: LyricsCacheEntry] = [:]
    private var order: [String] = []
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL, maxEntries: Int = 500) {
        self.directory = directory
        self.maxEntries = maxEntries
    }

    private func fileOf(_ key: String) -> URL? {
        let pattern = #"^[a-z0-9]{1,32}-[0-9a-f]{32}$"#
        guard key.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return directory.appendingPathComponent("\(key).json")
    }

    public func read(_ key: String) -> LyricsCacheEntry? {
        lock.withLock {
            if let entry = memory[key] {
                if let i = order.firstIndex(of: key) { order.remove(at: i); order.append(key) }
                return entry
            }
            guard let file = fileOf(key), FileManager.default.fileExists(atPath: file.path),
                  let data = try? Data(contentsOf: file),
                  let entry = try? decoder.decode(LyricsCacheEntry.self, from: data) else { return nil }
            memory[key] = entry
            order.append(key)
            if order.count > 64 {
                let evicted = order.removeFirst()
                memory.removeValue(forKey: evicted)
            }
            return entry
        }
    }

    public func write(_ key: String, _ entry: LyricsCacheEntry) {
        lock.withLock {
            memory[key] = entry
            if let i = order.firstIndex(of: key) { order.remove(at: i) }
            order.append(key)
            if order.count > 64 {
                let evicted = order.removeFirst()
                memory.removeValue(forKey: evicted)
            }
            guard let file = fileOf(key) else { return }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try encoder.encode(entry)
                try data.write(to: file, options: .atomic)
                trim()
            } catch {
                // Caching is best effort.
            }
        }
    }

    public func clear() {
        lock.withLock {
            memory.removeAll()
            order.removeAll()
            if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for f in files { try? FileManager.default.removeItem(at: f) }
            }
        }
    }

    private func trim() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        if files.count <= maxEntries { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
        for f in sorted.prefix(files.count - maxEntries) { try? FileManager.default.removeItem(at: f) }
    }
}

public final class LyricsRepository: @unchecked Sendable {
    private let provider: any LyricsProvider
    private let cache: any LyricsCache
    private let consent: @Sendable () -> Bool
    private let now: @Sendable () -> Int64
    private let foundTtlMs: Int64
    private let missTtlMs: Int64
    private let lock = NSLock()
    private var inFlight: [String: Task<LyricsResult, Never>] = [:]

    public init(provider: any LyricsProvider, cache: any LyricsCache, consent: @escaping @Sendable () -> Bool,
                now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
                foundTtlMs: Int64 = 30 * 24 * 60 * 60 * 1000,
                missTtlMs: Int64 = 3 * 24 * 60 * 60 * 1000) {
        self.provider = provider
        self.cache = cache
        self.consent = consent
        self.now = now
        self.foundTtlMs = foundTtlMs
        self.missTtlMs = missTtlMs
    }

    public var attribution: LyricsAttribution { provider.attribution }

    public func lyrics(_ request: LyricsRequest) async -> LyricsResult {
        let key = keyOf(request)
        if let entry = cache.read(key) {
            if now() - entry.storedAt < (entry.lyrics != nil ? foundTtlMs : missTtlMs) {
                if let lyrics = entry.lyrics {
                    return .found(shown(lyrics, request), entry.credit ?? provider.attribution)
                }
                return .notFound
            }
        }
        if !consent() { return .needsConsent }
        let task: Task<LyricsResult, Never> = lock.withLock {
            if let existing = inFlight[key] { return existing }
            let created = Task { [self] () async -> LyricsResult in
                let answer = await provider.lookup(request)
                let result: LyricsResult
                switch answer {
                case .found(let lyrics, let credit):
                    let who = credit ?? provider.attribution
                    cache.write(key, LyricsCacheEntry(storedAt: now(), lyrics: lyrics, credit: who))
                    result = .found(shown(lyrics, request), who)
                case .notFound:
                    cache.write(key, LyricsCacheEntry(storedAt: now(), lyrics: nil, credit: nil))
                    result = .notFound
                case .offline:
                    result = .offline
                case .rateLimited(let retryInMs):
                    result = .rateLimited(retryInMs: retryInMs)
                case .failed:
                    result = .failed
                }
                lock.withLock { _ = inFlight.removeValue(forKey: key) }
                return result
            }
            inFlight[key] = created
            return created
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            // Do not cancel the shared request: another screen may be awaiting the same answer.
        }
    }

    private func shown(_ lyrics: Lyrics, _ request: LyricsRequest) -> Lyrics {
        LyricsFormatter.forPlayback(lyrics, durationMs: request.durationMs, title: request.title)
    }

    public func clear() { cache.clear() }

    public func keyOf(_ request: LyricsRequest) -> String {
        let fingerprint = [
            Self.keyVersion,
            request.key,
            request.title.trimmingCharacters(in: .whitespaces).lowercased(),
            request.artist.trimmingCharacters(in: .whitespaces).lowercased(),
            request.album?.trimmingCharacters(in: .whitespaces).lowercased() ?? "",
            String((request.durationMs ?? 0) / 2_000)
        ].joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(fingerprint.utf8))
        let hex = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(provider.id)-\(hex)"
    }

    private static let keyVersion = "v3"
}
