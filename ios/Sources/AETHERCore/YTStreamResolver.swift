// YTStreamResolver.swift — AETHERCore
// A song's audio, the way PODIUM resolves it (its D-97/D-98 walk): YouTube's own apps are asked in
// turn for the song, and a stream counts only once both its first and its last bytes have been
// served — a check of the first bytes alone passes streams that are refused seconds into playback.
// Measured 2026-11-03: `VISIONOS` plays; `IOS` and `ANDROID_VR` are refused without a PoToken but
// stay in the walk, after it, for when that changes.
//
// Nothing about the listener goes with these requests: a guest visitor per app, no cookies.
// Direct port of sources/youtube/.../YouTubeStreamResolver.kt.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The audio a source hands the player for one track.
public struct Stream: Sendable, Equatable {
    public let url: String
    public let headers: [String: String]
    public let mimeType: String?
    public let codec: String?
    public let bitrateKbps: Int?
    public let sampleRateHz: Int?
    public let bitDepth: Int?
    public let contentLength: Int64?
    /// When the address stops working (epoch ms), if it says.
    public let expiresAtMs: Int64?
    /// Stable across address changes: the cache keys on it, never on the url.
    public let cacheKey: String
    public init(url: String, headers: [String: String] = [:], mimeType: String? = nil, codec: String? = nil,
                bitrateKbps: Int? = nil, sampleRateHz: Int? = nil, bitDepth: Int? = nil,
                contentLength: Int64? = nil, expiresAtMs: Int64? = nil, cacheKey: String) {
        self.url = url; self.headers = headers; self.mimeType = mimeType; self.codec = codec
        self.bitrateKbps = bitrateKbps; self.sampleRateHz = sampleRateHz; self.bitDepth = bitDepth
        self.contentLength = contentLength; self.expiresAtMs = expiresAtMs; self.cacheKey = cacheKey
    }
}

/// A video's pictures, without its sound: the song's own audio is what plays, and the pictures follow it.
public struct VideoStream: Sendable, Equatable {
    public let url: String
    public let headers: [String: String]
    public let width: Int
    public let height: Int
    public let mimeType: String?
    public let codec: String?
    public let expiresAtMs: Int64?
    public init(url: String, headers: [String: String] = [:], width: Int, height: Int,
                mimeType: String? = nil, codec: String? = nil, expiresAtMs: Int64? = nil) {
        self.url = url; self.headers = headers; self.width = width; self.height = height
        self.mimeType = mimeType; self.codec = codec; self.expiresAtMs = expiresAtMs
    }
}

/// The player's own HTTP, as the resolver needs it: plain requests (no session, no cookies) and
/// range probes with their own short timeouts. Tests replace it with scripted answers.
public protocol YTMediaHTTP: Sendable {
    /// POST JSON to `url`; answers status, headers and the body.
    func postJSON(url: String, headers: [String: String], body: Data) async throws -> YTHTTPResponse
    /// GET `url` with `headers` (a range probe), answering status; the body is discarded.
    func head(url: String, headers: [String: String]) async throws -> Int
}

public struct YTMediaHTTPError: Error, Sendable {
    public let offline: Bool
    public init(offline: Bool) { self.offline = offline }
}

/// URLSession implementation of `YTMediaHTTP`: read timeout 12 s, call timeout 15 s for the API;
/// a separate probe session with a 6 s read timeout and a short call timeout, as Android's.
public final class URLSessionMediaHTTP: YTMediaHTTP, @unchecked Sendable {
    private let session: URLSession
    private let probe: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirectMediaDelegate(), delegateQueue: nil)
        let probeConfig = URLSessionConfiguration.ephemeral
        probeConfig.timeoutIntervalForRequest = 6
        probeConfig.timeoutIntervalForResource = 8
        probeConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        probeConfig.httpCookieStorage = nil
        probeConfig.httpShouldSetCookies = false
        probeConfig.urlCache = nil
        probe = URLSession(configuration: probeConfig, delegate: NoRedirectMediaDelegate(), delegateQueue: nil)
    }

    public func postJSON(url: String, headers: [String: String], body: Data) async throws -> YTHTTPResponse {
        guard let target = URL(string: url) else { throw YTMediaHTTPError(offline: false) }
        var request = URLRequest(url: target)
        request.httpMethod = "POST"
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = body
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw YTMediaHTTPError(offline: false) }
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .flatMap { Int64($0) }
            let capped = data.count > 12 * 1024 * 1024 ? Data(data.prefix(12 * 1024 * 1024)) : data
            return YTHTTPResponse(code: http.statusCode, body: capped, retryAfterSeconds: retryAfter)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let offline: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed,
                                               .dataNotAllowed, .internationalRoamingOff]
            throw YTMediaHTTPError(offline: offline.contains(error.code))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as YTMediaHTTPError {
            throw error
        } catch {
            throw YTMediaHTTPError(offline: false)
        }
    }

    public func head(url: String, headers: [String: String]) async throws -> Int {
        guard let target = URL(string: url) else { throw YTMediaHTTPError(offline: false) }
        var request = URLRequest(url: target)
        request.httpMethod = "GET"
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        do {
            let (_, response) = try await probe.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw YTMediaHTTPError(offline: false) }
            return http.statusCode
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let offline: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed]
            throw YTMediaHTTPError(offline: offline.contains(error.code))
        }
    }
}

private final class NoRedirectMediaDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public actor YTStreamResolver {
    public struct App: Sendable {
        public let name: String
        public let id: Int
        public let version: String
        public let userAgent: String
        public let device: [String: AnySendable]
    }

    /// A JSON value in a `Sendable` box, for the fixed client device maps.
    public enum AnySendable: Sendable {
        case string(String), int(Int)
    }

    public static let apps: [App] = [
        App(name: "VISIONOS", id: 101, version: "1.02",
            userAgent: "com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)",
            device: ["deviceMake": .string("Apple"), "deviceModel": .string("RealityDevice14,1"),
                     "osName": .string("visionOS"), "osVersion": .string("25.6.0.23O471")]),
        App(name: "IOS", id: 5, version: "21.03.2",
            userAgent: "com.google.ios.youtube/21.03.2(iPhone16,2; U; CPU iOS 18_7_2 like Mac OS X; US)",
            device: ["deviceMake": .string("Apple"), "deviceModel": .string("iPhone16,2"),
                     "osName": .string("iPhone"), "osVersion": .string("18.7.2.22H124")]),
        App(name: "ANDROID_VR", id: 28, version: "1.65.10",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            device: ["deviceMake": .string("Oculus"), "deviceModel": .string("Quest 3"),
                     "androidSdkVersion": .int(32), "osName": .string("Android"), "osVersion": .string("12L")])
    ]

    private static let api = "https://www.youtube.com/youtubei/v1"
    private static let visitorTTLMs: Int64 = 6 * 60 * 60 * 1000
    private static let expiryMarginMs: Int64 = 60_000
    private static let refusedMs: Int64 = 10 * 60_000
    private static let maxFormatsTried = 2
    private static let maxVideoFormatsTried = 3
    private static let efficientFloorBps: Int64 = 60_000

    private let http: any YTMediaHTTP
    private let region: @Sendable () -> String
    private let now: @Sendable () -> Int64

    private var visitors: [String: (String, Int64)] = [:]
    private var resolved: [String: Stream] = [:]
    /// Which app and format each resolved stream came from ("VISIONOS:251").
    private var servedVia: [String: String] = [:]
    /// Per song, the app and format that failed it lately, and since when.
    private var refused: [String: (Set<String>, Int64)] = [:]
    /// The app that served last goes first next time.
    private var lastServed: String?
    private var pictures: [String: VideoStream] = [:]

    public init(http: any YTMediaHTTP = URLSessionMediaHTTP(),
                region: @escaping @Sendable () -> String = { "US" },
                now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.http = http
        self.region = region
        self.now = now
    }

    // MARK: Audio

    /// - Parameter preferMP4: AVFoundation decodes AAC (m4a) everywhere; Opus in WebM not everywhere.
    ///   The player on Apple platforms asks for AAC first; Android's default order stays Opus first.
    public func resolve(videoId: String, efficient: Bool = false, preferMP4: Bool = false) async -> YTResult<Stream> {
        let key = "\(videoId)|\(efficient)|\(preferMP4)"
        if let cached = resolved[key], (cached.expiresAtMs ?? Int64.max) - now() > Self.expiryMarginMs {
            return .success(cached)
        }
        let order = Self.apps.sorted { ($0.name == lastServed ? 0 : 1) < ($1.name == lastServed ? 0 : 1) }
        var verdict: YTError = .notPlayable(nil)
        for app in order {
            let outcome: YTResult<Stream>
            do {
                outcome = try await tryApp(app, videoId: videoId, efficient: efficient, preferMP4: preferMP4)
            } catch let error as YTMediaHTTPError {
                if error.offline { return .failure(.offline) }
                outcome = .failure(.network)
            } catch {
                outcome = .failure(.network)
            }
            switch outcome {
            case .success(let stream):
                lastServed = app.name
                resolved[key] = stream
                servedVia[key] = "\(app.name):\(stream.cacheKey.components(separatedBy: ":").last ?? "")"
                return .success(stream)
            case .failure(let error):
                // A song gone or private for one app is gone for all; anything else, the next app may serve.
                if case .notFound = error { return .failure(error) }
                if case .rateLimited = error { return .failure(error) }
                verdict = error
            }
        }
        return .failure(verdict)
    }

    /// Let go of `videoId`'s stream, which the player was refused or couldn't play: the app and format
    /// that served it aren't asked for that song again for a while, so the next walk finds another.
    public func forget(videoId: String) {
        let failed = Set(servedVia.filter { $0.key.hasPrefix("\(videoId)|") }.map(\.value))
        if !failed.isEmpty {
            let earlier = refused[videoId].flatMap { now() - $0.1 < Self.refusedMs ? $0.0 : nil } ?? []
            refused[videoId] = (earlier.union(failed), now())
        }
        servedVia = servedVia.filter { !$0.key.hasPrefix("\(videoId)|") }
        resolved = resolved.filter { !$0.key.hasPrefix("\(videoId)|") }
        pictures = pictures.filter { !$0.key.hasPrefix("\(videoId)|") }
    }

    // MARK: Video

    /// A video's pictures alone, at most `maxHeight` lines, for playing in step with its audio: the
    /// tallest the app serves that every phone decodes in hardware (H.264 first, then VP9), at 30
    /// frames a second where there's a choice, checked to be served at both ends like the audio.
    public func video(videoId: String, maxHeight: Int) async -> YTResult<VideoStream> {
        let key = "\(videoId)|\(maxHeight)"
        if let cached = pictures[key], (cached.expiresAtMs ?? Int64.max) - now() > Self.expiryMarginMs {
            return .success(cached)
        }
        let order = Self.apps.sorted { ($0.name == lastServed ? 0 : 1) < ($1.name == lastServed ? 0 : 1) }
        var verdict: YTError = .notPlayable(nil)
        for app in order {
            let json: [String: Any]
            do {
                switch try await playerOf(app, videoId: videoId) {
                case .success(let value): json = value
                case .failure(let error):
                    if case .notFound = error { return .failure(error) }
                    if case .rateLimited = error { return .failure(error) }
                    verdict = error
                    continue
                }
            } catch let error as YTMediaHTTPError {
                if error.offline { return .failure(.offline) }
                verdict = .network
                continue
            } catch {
                verdict = .network
                continue
            }
            let formats: [[String: Any]] = YTJson.arr(YTJson.at(json, "streamingData", "adaptiveFormats"))
                .compactMap { $0 as? [String: Any] }
                .filter { (YTJson.str(YTJson.at($0, "mimeType")) ?? "").hasPrefix("video/") && YTJson.str(YTJson.at($0, "url")) != nil }
                .filter { let h = YTJson.long(YTJson.at($0, "height")) ?? 0; return h >= 1 && h <= Int64(maxHeight) }
                .filter { Self.codecRank($0) > 0 }
            let ranked = formats.sorted { a, b in
                let ha = YTJson.long(YTJson.at(a, "height")) ?? 0, hb = YTJson.long(YTJson.at(b, "height")) ?? 0
                if ha != hb { return ha > hb }
                let ca = Self.codecRank(a), cb = Self.codecRank(b)
                if ca != cb { return ca > cb }
                let fa = (YTJson.long(YTJson.at(a, "fps")) ?? 30) > 30 ? 1 : 0
                let fb = (YTJson.long(YTJson.at(b, "fps")) ?? 30) > 30 ? 1 : 0
                if fa != fb { return fa < fb }
                return (YTJson.long(YTJson.at(a, "bitrate")) ?? 0) > (YTJson.long(YTJson.at(b, "bitrate")) ?? 0)
            }
            for format in ranked.prefix(Self.maxVideoFormatsTried) {
                guard let url = YTJson.str(YTJson.at(format, "url")) else { continue }
                let length = YTJson.long(YTJson.at(format, "contentLength")) ?? Self.queryLong(url, "clen")
                guard await serves(url, userAgent: app.userAgent, length: length) else { continue }
                let mime = YTJson.str(YTJson.at(format, "mimeType")) ?? ""
                let stream = VideoStream(
                    url: url,
                    headers: ["User-Agent": app.userAgent],
                    width: Int(YTJson.long(YTJson.at(format, "width")) ?? 0),
                    height: Int(YTJson.long(YTJson.at(format, "height")) ?? 0),
                    mimeType: mime.components(separatedBy: ";").first,
                    codec: Self.codecOf(mime),
                    expiresAtMs: Self.queryLong(url, "expire").map { $0 * 1000 })
                pictures[key] = stream
                return .success(stream)
            }
            verdict = .notPlayable(formats.isEmpty ? "no video" : "refused")
        }
        return .failure(verdict)
    }

    /// H.264 decodes on every phone; VP9 on nearly all; anything else isn't asked for.
    private static func codecRank(_ format: [String: Any]) -> Int {
        let mime = YTJson.str(YTJson.at(format, "mimeType")) ?? ""
        if mime.contains("avc1") { return 2 }
        if mime.contains("vp9") || mime.contains("vp09") { return 1 }
        return 0
    }

    private static func codecOf(_ mime: String) -> String? {
        guard let range = mime.range(of: "codecs=\"") else { return nil }
        let rest = mime[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let codec = String(rest[..<end])
        return codec.isEmpty ? nil : codec
    }

    // MARK: Player

    /// One app's answer for `videoId`, checked to be playable and to be the video asked for.
    private func playerOf(_ app: App, videoId: String) async throws -> YTResult<[String: Any]> {
        let visitor = await visitorFor(app)
        let body = Self.playerBody(app: app, visitor: visitor, videoId: videoId, region: region())
        let response: YTHTTPResponse
        do {
            response = try await http.postJSON(url: "\(Self.api)/player?prettyPrint=false",
                                               headers: Self.appHeaders(app, visitor: visitor), body: body)
        } catch let error as YTMediaHTTPError {
            if error.offline { return .failure(.offline) }
            return .failure(.network)
        }
        if response.code == 429 {
            return .failure(.rateLimited(retryAfterMs: response.retryAfterSeconds.map { $0 * 1000 }))
        }
        guard (200...299).contains(response.code) else { return .failure(.server(response.code)) }
        guard let json = YTJson.parse(response.body) as? [String: Any] else { return .failure(.server(nil)) }
        let status = YTJson.str(YTJson.at(json, "playabilityStatus", "status"))
        switch status {
        case "OK": break
        case "ERROR": return .failure(.notFound("video"))
        default: return .failure(.notPlayable(YTJson.str(YTJson.at(json, "playabilityStatus", "reason"))))
        }
        if let got = YTJson.str(YTJson.at(json, "videoDetails", "videoId")), got != videoId {
            return .failure(.notPlayable("another video"))
        }
        return .success(json)
    }

    private func tryApp(_ app: App, videoId: String, efficient: Bool, preferMP4: Bool) async throws -> YTResult<Stream> {
        let player = try await playerOf(app, videoId: videoId)
        guard case .success(let json) = player else {
            if case .failure(let error) = player { return .failure(error) }
            return .failure(.server(nil))
        }

        let formats: [[String: Any]] = YTJson.arr(YTJson.at(json, "streamingData", "adaptiveFormats"))
            .compactMap { $0 as? [String: Any] }
            .filter { (YTJson.str(YTJson.at($0, "mimeType")) ?? "").hasPrefix("audio/") && YTJson.str(YTJson.at($0, "url")) != nil }
            // Dynamic-range-compressed copies are quieter, flatter versions of the same track.
            .filter { format in
                if YTJson.bool(YTJson.at(format, "isDrc")) == true { return false }
                if let xtags = YTJson.str(YTJson.at(format, "xtags")), xtags.lowercased().contains("drc") { return false }
                return true
            }
        if formats.isEmpty { return .failure(.notPlayable("no audio")) }
        let ranked: [[String: Any]]
        if efficient {
            let sorted = formats.sorted { (YTJson.long(YTJson.at($0, "bitrate")) ?? Int64.max) < (YTJson.long(YTJson.at($1, "bitrate")) ?? Int64.max) }
            let efficientFormats = sorted.drop { (YTJson.long(YTJson.at($0, "bitrate")) ?? 0) < Self.efficientFloorBps }
            ranked = Array(efficientFormats.isEmpty ? sorted : efficientFormats)
        } else if preferMP4 {
            // For AVPlayer: AAC (m4a) first, then the rest; higher bitrate first within each.
            ranked = formats.sorted { a, b in
                let ma = (YTJson.str(YTJson.at(a, "mimeType")) ?? "").contains("mp4")
                let mb = (YTJson.str(YTJson.at(b, "mimeType")) ?? "").contains("mp4")
                if ma != mb { return ma }
                return (YTJson.long(YTJson.at(a, "bitrate")) ?? 0) > (YTJson.long(YTJson.at(b, "bitrate")) ?? 0)
            }
        } else {
            // Opus first, then AAC; higher bitrate first within each.
            ranked = formats.sorted { a, b in
                let oa = (YTJson.str(YTJson.at(a, "mimeType")) ?? "").contains("opus")
                let ob = (YTJson.str(YTJson.at(b, "mimeType")) ?? "").contains("opus")
                if oa != ob { return oa }
                return (YTJson.long(YTJson.at(a, "bitrate")) ?? 0) > (YTJson.long(YTJson.at(b, "bitrate")) ?? 0)
            }
        }
        let failed: Set<String> = refused[videoId].flatMap { now() - $0.1 < Self.refusedMs ? $0.0 : nil } ?? []
        let candidates = ranked.filter { !failed.contains("\(app.name):\(YTJson.long(YTJson.at($0, "itag")).map(String.init) ?? "")") }
            .prefix(Self.maxFormatsTried)
        for format in candidates {
            guard let url = YTJson.str(YTJson.at(format, "url")) else { continue }
            let length = YTJson.long(YTJson.at(format, "contentLength")) ?? Self.queryLong(url, "clen")
            guard await serves(url, userAgent: app.userAgent, length: length) else { continue }
            let mime = YTJson.str(YTJson.at(format, "mimeType")) ?? ""
            return .success(Stream(
                url: url,
                headers: ["User-Agent": app.userAgent],
                mimeType: mime.components(separatedBy: ";").first,
                codec: Self.codecOf(mime),
                bitrateKbps: YTJson.long(YTJson.at(format, "bitrate")).map { Int($0 / 1000) },
                sampleRateHz: YTJson.str(YTJson.at(format, "audioSampleRate")).flatMap { Int($0) },
                contentLength: length,
                expiresAtMs: Self.queryLong(url, "expire").map { $0 * 1000 },
                cacheKey: "ytm:\(videoId):\(YTJson.long(YTJson.at(format, "itag")).map(String.init) ?? "0")"))
        }
        return .failure(.notPlayable("refused"))
    }

    /// Both ends of the stream answer: the open-ended request the player sends, and the last two bytes.
    private func serves(_ url: String, userAgent: String, length: Int64?) async -> Bool {
        let headOk = await rangeOk(url, userAgent: userAgent, range: "0-")
        if !headOk { return false }
        if let length, length > 2 {
            return await rangeOk(url, userAgent: userAgent, range: "\(length - 2)-\(length - 1)")
        }
        return true
    }

    private func rangeOk(_ url: String, userAgent: String, range: String) async -> Bool {
        do {
            let code = try await http.head(url: url, headers: ["User-Agent": userAgent, "Range": "bytes=\(range)"])
            return (200...299).contains(code)
        } catch {
            return false
        }
    }

    private func visitorFor(_ app: App) async -> String? {
        if let cached = visitors[app.name], now() - cached.1 < Self.visitorTTLMs { return cached.0 }
        let context: [String: Any] = ["context": ["client": Self.clientContext(app: app, visitor: nil, region: region())]]
        guard let body = try? JSONSerialization.data(withJSONObject: context, options: []) else { return nil }
        guard let response = try? await http.postJSON(url: "\(Self.api)/visitor_id?prettyPrint=false",
                                                      headers: Self.appHeaders(app, visitor: nil), body: body),
              (200...299).contains(response.code),
              let json = YTJson.parse(response.body) as? [String: Any],
              let visitor = YTJson.str(YTJson.at(json, "responseContext", "visitorData")) else { return nil }
        visitors[app.name] = (visitor, now())
        return visitor
    }

    private static func clientContext(app: App, visitor: String?, region: String) -> [String: Any] {
        var client: [String: Any] = [
            "clientName": app.name,
            "clientVersion": app.version,
            "hl": "en",
            "gl": region.count == 2 ? region.uppercased() : "US"
        ]
        for (key, value) in app.device {
            switch value {
            case .string(let s): client[key] = s
            case .int(let i): client[key] = i
            }
        }
        if let visitor { client["visitorData"] = visitor }
        return client
    }

    private static func appHeaders(_ app: App, visitor: String?) -> [String: String] {
        var headers = [
            "Content-Type": "application/json",
            "User-Agent": app.userAgent,
            "X-Youtube-Client-Name": String(app.id),
            "X-Youtube-Client-Version": app.version
        ]
        if let visitor { headers["X-Goog-Visitor-Id"] = visitor }
        return headers
    }

    private static func playerBody(app: App, visitor: String?, videoId: String, region: String) -> Data {
        let body: [String: Any] = [
            "context": [
                "client": clientContext(app: app, visitor: visitor, region: region),
                "user": ["lockedSafetyMode": false]
            ],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
            "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [])) ?? Data()
    }

    private static func queryLong(_ url: String, _ name: String) -> Int64? {
        guard let query = url.components(separatedBy: "?").dropFirst().first else { return nil }
        for part in query.components(separatedBy: "&") where part.hasPrefix("\(name)=") {
            return Int64(part.components(separatedBy: "=").dropFirst().joined(separator: "="))
        }
        return nil
    }
}
