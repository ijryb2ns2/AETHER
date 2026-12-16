// YouTubeMusicStreamResolver.swift — direct, open YouTube Music audio stream lookup.
// The resolver itself is AETHERCore's port of the Android walk (VISIONOS first, both ends of a
// stream probed). This file adapts it to what the player needs: a URL plus the headers it must
// be fetched with. No cookies, DRM, or signature deciphering: an unserved format fails rather
// than opening a web page.
// GPL-3.0 — AETHER.

import Foundation

struct YouTubeAudioStream: Sendable {
    let url: URL
    let mimeType: String
    let bitrate: Int
    let userAgent: String
    let headers: [String: String]
    let expiresAtMs: Int64?

    init(url: URL, mimeType: String, bitrate: Int, userAgent: String, headers: [String: String] = [:], expiresAtMs: Int64? = nil) {
        self.url = url
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.userAgent = userAgent
        self.headers = headers
        self.expiresAtMs = expiresAtMs
    }
}

enum StreamResolveError: LocalizedError {
    case invalidVideoID
    case unavailable(String)
    case noPlayableFormat
    case offline
    case rateLimited(retryAfterSeconds: Int64?)

    var errorDescription: String? {
        switch self {
        case .invalidVideoID:
            return "That recording can't be played here."
        case .unavailable(let reason):
            return "YouTube Music won't play this recording here (\(reason))."
        case .noPlayableFormat:
            return "No playable audio format was offered for this recording."
        case .offline:
            return "You're offline. Connect to play YouTube Music."
        case .rateLimited:
            return "YouTube Music asked AETHER to slow down. Try again in a moment."
        }
    }
}

/// A song's pictures, without its sound: the audio it is joined to comes from `YouTubeAudioStream`.
struct YouTubeVideoStream: Sendable {
    let url: URL
    let headers: [String: String]
    let width: Int
    let height: Int
}

final class YouTubeMusicStreamResolver: @unchecked Sendable {
    private let resolver: YTStreamResolver

    init(resolver: YTStreamResolver = YTStreamResolver(
        region: { Locale.current.region?.identifier ?? "US" })) {
        self.resolver = resolver
    }

    /// AAC first: AVPlayer decodes it everywhere, while Opus in WebM not on every device.
    /// - Parameter efficient: Settings → Data saver — let the service pick the smaller stream,
    ///   as Android's efficient flag does, instead of the best one up to the format's limit.
    func resolve(videoID: String, efficient: Bool = false) async throws -> YouTubeAudioStream {
        guard !videoID.isEmpty,
              videoID.range(of: #"^[A-Za-z0-9_-]{6,20}$"#, options: .regularExpression) != nil else {
            throw StreamResolveError.invalidVideoID
        }
        // Some rows the service lists are pages, not recordings: an album's own MPRE id, a playlist
        // (MPLA…, OLAK…), a browse tab. The service serves no audio for them, and the bare
        // "unavailable" that came back read like a broken app rather than an unplayable row.
        let pagePrefixes = ["MPRE", "MPLA", "MPED", "MPTE", "OLAK", "FEmusic"]
        guard !pagePrefixes.contains(where: { videoID.hasPrefix($0) }) else {
            throw StreamResolveError.unavailable("this row opens a page rather than playing a recording")
        }
        switch await resolver.resolve(videoId: videoID, efficient: efficient, preferMP4: true) {
        case .success(let stream):
            guard let url = URL(string: stream.url) else { throw StreamResolveError.noPlayableFormat }
            let userAgent = stream.headers["User-Agent"] ?? ""
            return YouTubeAudioStream(url: url, mimeType: stream.mimeType ?? "",
                                      bitrate: stream.bitrateKbps ?? 0, userAgent: userAgent,
                                      headers: stream.headers, expiresAtMs: stream.expiresAtMs)
        case .failure(let error):
            switch error {
            case .offline: throw StreamResolveError.offline
            case .rateLimited(let ms): throw StreamResolveError.rateLimited(retryAfterSeconds: ms.map { $0 / 1000 })
            case .notPlayable(let reason): throw StreamResolveError.unavailable(reason ?? "unavailable")
            case .notFound: throw StreamResolveError.unavailable("removed")
            case .authRequired, .authExpired: throw StreamResolveError.unavailable("sign-in required")
            case .network, .server: throw StreamResolveError.unavailable("unavailable")
            }
        }
    }

    /// A song's pictures at most `height` lines high. The service serves them silent, so the
    /// player joins them to `resolve(videoID:)`'s sound.
    func resolveVideo(videoID: String, height: Int = 720) async throws -> YouTubeVideoStream {
        switch await resolver.video(videoId: videoID, maxHeight: height) {
        case .success(let stream):
            guard let url = URL(string: stream.url) else { throw StreamResolveError.noPlayableFormat }
            return YouTubeVideoStream(url: url, headers: stream.headers,
                                      width: stream.width, height: stream.height)
        case .failure(let error):
            switch error {
            case .offline: throw StreamResolveError.offline
            case .rateLimited(let ms): throw StreamResolveError.rateLimited(retryAfterSeconds: ms.map { $0 / 1000 })
            case .notPlayable(let reason): throw StreamResolveError.unavailable(reason ?? "no video")
            case .notFound: throw StreamResolveError.unavailable("removed")
            case .authRequired, .authExpired: throw StreamResolveError.unavailable("sign-in required")
            case .network, .server: throw StreamResolveError.unavailable("unavailable")
            }
        }
    }

    /// Let the next walk skip what the player was refused for this song.
    func forget(videoID: String) async {
        await resolver.forget(videoId: videoID)
    }
}
