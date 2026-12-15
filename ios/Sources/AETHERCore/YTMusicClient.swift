// YTMusicClient.swift — AETHERCore
// The YouTube Music web catalogue client + `YouTubeMusic` facade, a direct port of
// ytmusic/.../YouTubeMusicClient.kt and YouTubeMusic.kt (with Session.kt's SAPISIDHASH and
// Transport.kt's host allowlist). It asks the JSON endpoints the music.youtube.com page itself
// uses — browse, search, suggestions, the up-next list, likes and the account menu — as the web
// client (`WEB_REMIX`) at the version the page reports, with the page's guest visitor id and the
// country the page detected. Never asks for streams; playback is separate (YTStreamResolver).
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Session

/// A signed-in YouTube Music web session: the cookies Google's own sign-in page left behind.
/// Never appears in logs or error text. Port of ytmusic/.../Session.kt.
public struct YouTubeMusicWebSession: Sendable, Equatable {
    private let cookies: [(String, String)]
    private let apiSecret: String

    public var cookieHeader: String { cookies.map { "\($0.0)=\($0.1)" }.joined(separator: "; ") }

    /// The `Authorization` header the web player sends: the time, and a SHA-1 of the time, the
    /// session's API secret and the origin. Recomputed for every request.
    public func authorization(nowSeconds: Int64, origin: String = YTMusicClient.origin) -> String {
        let input = Data("\(nowSeconds) \(apiSecret) \(origin)".utf8)
        let digest = Insecure.SHA1.hash(data: input)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(nowSeconds)_\(hex)"
    }

    /// Parse a `Cookie` header ("a=1; b=2"). Blank names and values are dropped.
    public static func parse(_ header: String?) -> YouTubeMusicWebSession? {
        guard let header, !header.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var values: [String: String] = [:]
        for part in header.split(separator: ";") {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let name = part[..<equals].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = part[part.index(after: equals)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !value.isEmpty, !name.contains(where: \.isWhitespace) else { continue }
            values[name] = value
        }
        guard let secret = values["SAPISID"] ?? values["__Secure-3PAPISID"] ?? values["__Secure-1PAPISID"] else {
            return nil
        }
        return YouTubeMusicWebSession(cookies: values.sorted { $0.key < $1.key }.map { ($0.key, $0.value) },
                                      apiSecret: secret)
    }

    public static func == (lhs: YouTubeMusicWebSession, rhs: YouTubeMusicWebSession) -> Bool {
        lhs.cookieHeader == rhs.cookieHeader
    }
}

// MARK: - Transport

public struct YTHTTPResponse: Sendable {
    public let code: Int
    public let body: Data
    public let retryAfterSeconds: Int64?
    public init(code: Int, body: Data, retryAfterSeconds: Int64? = nil) {
        self.code = code; self.body = body; self.retryAfterSeconds = retryAfterSeconds
    }
    public init(code: Int, text: String, retryAfterSeconds: Int64? = nil) {
        self.init(code: code, body: Data(text.utf8), retryAfterSeconds: retryAfterSeconds)
    }
}

/// Thrown by a transport when the network is down. `offline` is true when there is no connection
/// at all (DNS failure, airplane mode); false for a failure part way (timeout, reset).
public struct YTTransportError: Error, Sendable {
    public let offline: Bool
    public init(offline: Bool) { self.offline = offline }
}

/// The network, as the client needs it. Tests replace it with scripted answers.
public protocol YTTransport: Sendable {
    func send(method: String, url: String, headers: [String: String], body: Data?) async throws -> YTHTTPResponse
}

/// URLSession transport. Only https to the music service's own hosts is allowed; answers are
/// capped in size; neither URLs, headers (which carry the session) nor exception messages leave it.
public final class URLSessionTransport: YTTransport, @unchecked Sendable {
    private let session: URLSession

    public init(timeout: TimeInterval = 15) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    private static let allowedHostSuffixes = ["music.youtube.com", "www.youtube.com", "googleusercontent.com",
                                              "ytimg.com", "ggpht.com"]

    public static func isAllowedHost(_ url: String) -> Bool {
        guard let host = URLComponents(string: url)?.host?.lowercased() else { return false }
        return allowedHostSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    public func send(method: String, url: String, headers: [String: String], body: Data?) async throws -> YTHTTPResponse {
        guard url.hasPrefix("https://"), Self.isAllowedHost(url), let target = URL(string: url) else {
            throw YTTransportError(offline: false)
        }
        var request = URLRequest(url: target)
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = body
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw YTTransportError(offline: false) }
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .flatMap { Int64($0) }
            let capped = data.count > 12 * 1024 * 1024 ? Data(data.prefix(12 * 1024 * 1024)) : data
            return YTHTTPResponse(code: http.statusCode, body: capped, retryAfterSeconds: retryAfter)
        } catch let error as YTTransportError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let offline: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed,
                                               .dataNotAllowed, .internationalRoamingOff]
            throw YTTransportError(offline: offline.contains(error.code))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YTTransportError(offline: false)
        }
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // An answer that redirects is a failure (the page fetch asks again with the session).
        completionHandler(nil)
    }
}

// MARK: - Client

/// Reads the client version, visitor id and visitor's country the music page was served with.
public enum YTPageConfigParser {
    public struct Facts: Equatable, Sendable {
        public let version: String
        public let visitor: String?
        public let region: String?
    }
    private static let version = try! NSRegularExpression(pattern: #"\"INNERTUBE_CLIENT_VERSION\"\s*:\s*\"([0-9][0-9.]{4,40})\""#)
    private static let visitor = try! NSRegularExpression(pattern: #"\"VISITOR_DATA\"\s*:\s*\"([A-Za-z0-9%_=\-]{8,2000})\""#)
    private static let country = try! NSRegularExpression(pattern: #"\"INNERTUBE_CONTEXT_GL\"\s*:\s*\"([A-Za-z]{2})\""#)

    private static func capture(_ regex: NSRegularExpression, _ html: String) -> String? {
        guard let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }

    public static func parse(_ html: String) -> Facts? {
        guard let v = capture(version, html) else { return nil }
        return Facts(version: v, visitor: capture(visitor, html), region: capture(country, html)?.uppercased())
    }
}

public actor YTMusicClient {
    public static let origin = "https://music.youtube.com"
    private static let api = "https://music.youtube.com/youtubei/v1/"
    private static let clientName = "WEB_REMIX"
    private static let clientId = "67"
    /// Used only until the page says otherwise (and when it can't be read). Seen live 2026-11-03.
    public static let fallbackClientVersion = "1.20261031.09.00"
    /// What's sent in place of a language or country the service refuses.
    public static let fallbackLanguage = "en"
    public static let fallbackRegion = "US"
    private static let configTTLMs: Int64 = 6 * 60 * 60 * 1000
    private static let configRetryMs: Int64 = 5 * 60 * 1000
    /// The desktop browser the music page is asked as (its pages differ by browser).
    public static let desktopUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"
    private static let staleClient = YTError.server(-400)

    private struct PageConfig {
        let version: String
        let visitorData: String?
        let loadedAt: Int64
        let region: String?
    }

    private let transport: any YTTransport
    private let userAgent: @Sendable () -> String
    private let session: @Sendable () -> YouTubeMusicWebSession?
    private let language: @Sendable () -> String
    private let region: @Sendable () -> String
    private let now: @Sendable () -> Int64
    private let onBehalfOf: @Sendable () -> String?

    private var config: PageConfig?
    private var refusedLanguage: String?
    private var refusedRegion: String?

    public init(transport: any YTTransport = URLSessionTransport(),
                userAgent: @escaping @Sendable () -> String = { YTMusicClient.desktopUserAgent },
                session: @escaping @Sendable () -> YouTubeMusicWebSession? = { nil },
                language: @escaping @Sendable () -> String = { "en" },
                region: @escaping @Sendable () -> String = { "US" },
                now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
                onBehalfOf: @escaping @Sendable () -> String? = { nil }) {
        self.transport = transport
        self.userAgent = userAgent
        self.session = session
        self.language = language
        self.region = region
        self.now = now
        self.onBehalfOf = onBehalfOf
    }

    public var signedIn: Bool { session() != nil }

    private func hl() -> String {
        let value = language().trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == refusedLanguage { return Self.fallbackLanguage }
        return value
    }
    /// Where the page found the listener to be; the phone's own country only when the page couldn't say.
    private func place() -> String {
        ((config?.region ?? region())).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
    private func gl() -> String {
        let value = place()
        if value.count != 2 || value == refusedRegion { return Self.fallbackRegion }
        return value
    }

    // MARK: Endpoints

    public func browse(browseId: String, params: String? = nil, continuation: YTContinuation? = nil,
                       formData: [String: Any]? = nil) async -> YTResult<[String: Any]> {
        await call("browse", continuation: continuation) { body in
            if continuation == nil {
                body["browseId"] = browseId
                if let params { body["params"] = params }
                if let formData { body["formData"] = formData }
            }
        }
    }

    public func search(query: String, params: String? = nil, continuation: YTContinuation? = nil) async -> YTResult<[String: Any]> {
        await call("search", continuation: continuation) { body in
            if continuation == nil {
                body["query"] = query
                if let params { body["params"] = params }
            }
        }
    }

    public func searchSuggestions(input: String) async -> YTResult<[String: Any]> {
        await call("music/get_search_suggestions", continuation: nil) { body in body["input"] = input }
    }

    /// The watch-next list: a song's details, the queue (or radio) that follows it, its lyrics and related tabs.
    public func next(videoId: String?, playlistId: String?, params: String? = nil,
                     continuation: YTContinuation? = nil) async -> YTResult<[String: Any]> {
        await call("next", continuation: continuation) { body in
            if continuation == nil {
                if let videoId { body["videoId"] = videoId }
                if let playlistId { body["playlistId"] = playlistId }
                if let params { body["params"] = params }
                body["isAudioOnly"] = true
                body["enablePersistentPlaylistPanel"] = true
            }
        }
    }

    /// Songs by their ids, as a queue takes them in: each with its length.
    public func queue(videoIds: [String]) async -> YTResult<[String: Any]> {
        await call("music/get_queue", continuation: nil) { body in body["videoIds"] = videoIds }
    }

    public func like(videoId: String, liked: Bool) async -> YTResult<[String: Any]> {
        await call(liked ? "like/like" : "like/removelike", continuation: nil) { body in
            body["target"] = ["videoId": videoId]
        }
    }

    public func accountMenu() async -> YTResult<[String: Any]> {
        await call("account/account_menu", continuation: nil) { _ in }
    }

    /// A new playlist in the signed-in account, as YouTube Music's own page makes one.
    public func createPlaylist(title: String, description: String?, privacy: String,
                               videoIds: [String]) async -> YTResult<[String: Any]> {
        await call("playlist/create", continuation: nil) { body in
            body["title"] = title
            body["description"] = description ?? ""
            body["privacyStatus"] = privacy
            if !videoIds.isEmpty { body["videoIds"] = videoIds }
        }
    }

    /// Changes to one of the account's playlists (`playlistId` without "VL").
    public func editPlaylist(playlistId: String, actions: [[String: Any]]) async -> YTResult<[String: Any]> {
        await call("browse/edit_playlist", continuation: nil) { body in
            body["playlistId"] = playlistId
            body["actions"] = actions
        }
    }

    public func deletePlaylist(playlistId: String) async -> YTResult<[String: Any]> {
        await call("playlist/delete", continuation: nil) { body in body["playlistId"] = playlistId }
    }

    // MARK: Requests

    private func call(_ endpoint: String, continuation: YTContinuation?,
                      fields: @escaping (inout [String: Any]) -> Void) async -> YTResult<[String: Any]> {
        // The page first: it says where the listener is.
        _ = await pageConfig()
        let first = await attempt(endpoint, continuation, fields, hl(), gl())
        if !isRefused(first) { return first }
        // A 400 can mean the page has moved on to a newer client version: learn it, try once more.
        config = nil
        _ = await pageConfig()
        let hl2 = hl()
        let gl2 = gl()
        let second = await attempt(endpoint, continuation, fields, hl2, gl2)
        if !isRefused(second) { return second }
        // Still refused: the phone's language or its country may be one the service doesn't take.
        // Each is tried in turn without it, and what proves refused is remembered.
        if hl2 != Self.fallbackLanguage {
            let r = await attempt(endpoint, continuation, fields, Self.fallbackLanguage, gl2)
            if case .success = r {
                refusedLanguage = language().trimmingCharacters(in: .whitespacesAndNewlines)
                return r
            }
            if !isRefused(r) { return r }
        }
        if gl2 != Self.fallbackRegion {
            let r = await attempt(endpoint, continuation, fields, hl2, Self.fallbackRegion)
            if case .success = r {
                refusedRegion = place()
                return r
            }
            if !isRefused(r) { return r }
            if hl2 != Self.fallbackLanguage {
                let both = await attempt(endpoint, continuation, fields, Self.fallbackLanguage, Self.fallbackRegion)
                if case .success = both {
                    refusedLanguage = language().trimmingCharacters(in: .whitespacesAndNewlines)
                    refusedRegion = place()
                    return both
                }
                if !isRefused(both) { return both }
            }
        }
        return .failure(.server(400))
    }

    private func isRefused(_ result: YTResult<[String: Any]>) -> Bool {
        if case .failure(let error) = result { return error == Self.staleClient }
        return false
    }

    private func attempt(_ endpoint: String, _ continuation: YTContinuation?,
                         _ fields: (inout [String: Any]) -> Void,
                         _ hl: String, _ gl: String) async -> YTResult<[String: Any]> {
        let cfg = await pageConfig()
        let signedIn = session()
        let page = signedIn != nil ? onBehalfOf() : nil
        var client: [String: Any] = [
            "clientName": Self.clientName,
            "clientVersion": cfg.version,
            "hl": hl,
            "gl": gl
        ]
        if let visitor = cfg.visitorData { client["visitorData"] = visitor }
        var user: [String: Any] = [:]
        if let page { user["onBehalfOfUser"] = page }
        var body: [String: Any] = ["context": ["client": client, "user": user]]
        if continuation?.inBody == true, let continuation { body["continuation"] = continuation.token }
        fields(&body)
        var urlString = Self.api + endpoint + "?prettyPrint=false"
        if let continuation, !continuation.inBody {
            let token = Self.urlEncoded(continuation.token)
            urlString += "&ctoken=\(token)&continuation=\(token)&type=next"
        }
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Accept-Language": hl,
            "User-Agent": userAgent(),
            "Origin": Self.origin,
            "X-Origin": Self.origin,
            "Referer": Self.origin + "/",
            "X-Youtube-Client-Name": Self.clientId,
            "X-Youtube-Client-Version": cfg.version
        ]
        if let visitor = cfg.visitorData { headers["X-Goog-Visitor-Id"] = visitor }
        if let signedIn {
            headers["Cookie"] = signedIn.cookieHeader
            headers["Authorization"] = signedIn.authorization(nowSeconds: now() / 1000, origin: Self.origin)
            headers["X-Goog-AuthUser"] = "0"
        }
        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: body, options: [])
        } catch {
            return .failure(.server(nil))
        }
        let response: YTHTTPResponse
        do {
            response = try await transport.send(method: "POST", url: urlString, headers: headers, body: data)
        } catch is CancellationError {
            return .failure(.network)
        } catch let error as YTTransportError {
            return .failure(error.offline ? .offline : .network)
        } catch {
            return .failure(.network)
        }
        return interpret(response, signedIn: signedIn != nil)
    }

    /// URLEncoder.encode(token, "UTF-8"): unreserved characters stay, a space becomes "+".
    static func urlEncoded(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-*_")
        return text.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: "%20", with: "+") ?? text
    }

    private func interpret(_ response: YTHTTPResponse, signedIn: Bool) -> YTResult<[String: Any]> {
        switch response.code {
        case 200...299: break
        case 400: return .failure(Self.staleClient)
        case 401: return .failure(signedIn ? .authExpired : .authRequired)
        case 403: return .failure(signedIn ? .authExpired : .server(403))
        case 404: return .failure(.notFound("page"))
        case 429: return .failure(.rateLimited(retryAfterMs: response.retryAfterSeconds.map { $0 * 1000 }))
        default: return .failure(.server(response.code))
        }
        guard let json = YTJson.parse(response.body) as? [String: Any] else { return .failure(.server(nil)) }
        // An answer that says it isn't signed in, to a signed-in request: the session has ended.
        if signedIn && loggedInFlag(json) == "0" { return .failure(.authExpired) }
        return .success(json)
    }

    private func loggedInFlag(_ json: [String: Any]) -> String? {
        let params = YTJson.arr(YTJson.at(json, "responseContext", "serviceTrackingParams"))
            .flatMap { YTJson.arr(YTJson.at($0, "params")) }
        guard let found = params.first(where: { YTJson.str(YTJson.at($0, "key")) == "logged_in" }) else { return nil }
        return YTJson.str(YTJson.at(found, "value"))
    }

    // MARK: The page's own configuration

    private func pageConfig() async -> PageConfig {
        if let config, now() - config.loadedAt < Self.configTTLMs { return config }
        let loaded = await loadPageConfig()
            ?? PageConfig(version: Self.fallbackClientVersion, visitorData: nil,
                          loadedAt: now() - Self.configTTLMs + Self.configRetryMs, region: nil)
        config = loaded
        return loaded
    }

    private func loadPageConfig() async -> PageConfig? {
        var page = await fetchPage(cookie: nil)
        // Without cookies the page can answer with a redirect instead (in some regions, to a cookie
        // consent page). A session already carries the choices made on the sign-in page, so ask
        // once more with it rather than falling back to a client version that will age.
        if page == nil || !(200...299).contains(page!.code) {
            if let signedIn = session() {
                page = await fetchPage(cookie: signedIn.cookieHeader)
            }
        }
        guard let page, (200...299).contains(page.code) else { return nil }
        guard let html = String(data: page.body, encoding: .utf8),
              let facts = YTPageConfigParser.parse(html) else { return nil }
        return PageConfig(version: facts.version, visitorData: facts.visitor, loadedAt: now(), region: facts.region)
    }

    private func fetchPage(cookie: String?) async -> YTHTTPResponse? {
        var headers = ["User-Agent": userAgent(), "Accept-Language": hl()]
        if let cookie { headers["Cookie"] = cookie }
        do {
            return try await transport.send(method: "GET", url: Self.origin + "/", headers: headers, body: nil)
        } catch {
            return nil
        }
    }
}

// MARK: - Facade

/// YouTube Music's catalogue, as the app uses it: every page the official app shows, as typed
/// values. Guest by default; with a session it answers as the signed-in account. Port of
/// ytmusic/.../YouTubeMusic.kt over the async client. Never throws: every call answers a `YTResult`.
public final class YouTubeMusic: Sendable {
    public static let home = "FEmusic_home"
    public static let explore = "FEmusic_explore"
    public static let charts = "FEmusic_charts"
    public static let moods = "FEmusic_moods_and_genres"
    public static let newReleases = "FEmusic_new_releases"
    public static let newAlbums = "FEmusic_new_releases_albums"
    public static let newVideos = "FEmusic_new_releases_videos"
    public static let podcasts = "FEmusic_podcasts"
    public static let history = "FEmusic_history"
    public static let libraryPlaylists = "FEmusic_liked_playlists"
    public static let libraryAlbums = "FEmusic_liked_albums"
    public static let libraryArtists = "FEmusic_library_corpus_track_artists"
    public static let librarySongs = "FEmusic_liked_videos"
    public static let likedPlaylist = "LM"
    private static let privateStatus = "PRIVATE"
    private static let editsAtOnce = 100
    private static let maxPages = 100
    private static let maxPlaylistPages = 20
    private static let queueAtOnce = 50

    public let client: YTMusicClient

    public init(language: @escaping @Sendable () -> String = { "en" },
                region: @escaping @Sendable () -> String = { "US" },
                userAgent: @escaping @Sendable () -> String = { YTMusicClient.desktopUserAgent },
                session: @escaping @Sendable () -> YouTubeMusicWebSession? = { nil },
                onBehalfOf: @escaping @Sendable () -> String? = { nil },
                transport: any YTTransport = URLSessionTransport()) {
        client = YTMusicClient(transport: transport, userAgent: userAgent, session: session,
                               language: language, region: region, onBehalfOf: onBehalfOf)
    }

    public var signedIn: Bool { get async { await client.signedIn } }

    // MARK: Home

    /// Home's first page: its chips, background and first shelves. Continue with `homeMore`.
    public func home() async -> YTResult<Feed> {
        await client.browse(browseId: Self.home).map { YTMapping.feed(YTMusicParser.home($0)) }
    }
    /// Home filtered by one of its chips ("Relax", "Podcasts"…).
    public func home(chip: YTChip) async -> YTResult<Feed> {
        await client.browse(browseId: chip.destination.browseId, params: chip.destination.params)
            .map { YTMapping.feed(YTMusicParser.home($0)) }
    }
    /// More of Home's shelves (no chips, no background).
    public func homeMore(continuation: YTContinuation) async -> YTResult<Feed> {
        await client.browse(browseId: Self.home, continuation: continuation)
            .map { YTMapping.feed(YTMusicParser.home($0)) }
    }

    // MARK: Explore, charts, moods, new releases, podcasts

    public func exploreFeed() async -> YTResult<ExploreFeed> {
        await client.browse(browseId: Self.explore).map { YTMapping.explore(YTMusicParser.explore($0)) }
    }

    /// The charts for `countryCode` (ISO 3166 alpha-2, "ZZ" for Global), or where the listener is.
    public func chartsFeed(countryCode: String? = nil) async -> YTResult<ChartsFeed> {
        let form: [String: Any]? = countryCode.map { ["selectedValues": [$0]] }
        return await client.browse(browseId: Self.charts, formData: form).map { YTMapping.charts(YTMusicParser.charts($0)) }
    }

    public func moodGroups() async -> YTResult<[DomainMoodGroup]> {
        await client.browse(browseId: Self.moods).map { YTMapping.moods(YTMusicParser.moods($0)) }
    }

    public func newReleasesFeed() async -> YTResult<Feed> { await browse(YTDestination(Self.newReleases)) }
    public func newAlbumsFeed() async -> YTResult<Feed> { await browse(YTDestination(Self.newAlbums)) }
    public func newVideosFeed() async -> YTResult<Feed> { await browse(YTDestination(Self.newVideos)) }
    public func podcastsFeed() async -> YTResult<Feed> { await browse(YTDestination(Self.podcasts)) }

    /// Any page of shelves a tile, chip or "More" opens: a mood or genre, a shelf's full list.
    public func browse(_ destination: YTDestination) async -> YTResult<Feed> {
        await client.browse(browseId: destination.browseId, params: destination.params)
            .map { YTMapping.browsePage(YTMusicParser.browsePage($0)) }
    }
    public func browse(_ destination: Destination) async -> YTResult<Feed> {
        await browse(YTMapping.ytDestination(destination))
    }
    public func browseMore(continuation: YTContinuation) async -> YTResult<Feed> {
        await client.browse(browseId: "", continuation: continuation)
            .map { YTMapping.browsePage(YTMusicParser.browsePage($0)) }
    }

    // MARK: Albums, playlists, artists

    public func album(browseId: String) async -> YTResult<AlbumPage> {
        await client.browse(browseId: browseId).flatMap { json in
            guard let collection = YTMusicParser.collection(json, albumPage: true) else {
                return .failure(.server(nil))
            }
            return .success(YTMapping.albumPage(collection, browseId: browseId))
        }
    }

    /// A playlist by its id (without "VL"): charts, mixes, the listener's own.
    public func playlist(playlistId: String) async -> YTResult<PlaylistPage> {
        let id = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        return await client.browse(browseId: "VL" + id).flatMap { json in
            guard let collection = YTMusicParser.collection(json, albumPage: false) else {
                return .failure(.server(nil))
            }
            return .success(YTMapping.playlistPage(collection, playlistId: id))
        }
    }

    /// A playlist with every track its continuations give (up to `maxPlaylistPages` more).
    public func playlistTracks(playlistId: String) async -> YTResult<PlaylistPage> {
        let first: YTResult<PlaylistPage> = await playlist(playlistId: playlistId)
        guard case .success(let page) = first else {
            if case .failure(let error) = first { return .failure(error) }
            return .failure(.server(nil))
        }
        let tracks = await allTracks(from: page.tracks, next: page.next)
        return .success(PlaylistPage(playlist: page.playlist, tracks: tracks, details: page.details,
                                     description: page.description, next: nil, editable: page.editable))
    }

    /// Every track of a collection page — an album (MPRE…), an artist's page (UC…, MPLAUC…: its
    /// top songs), a playlist (its id, with or without "VL") — and its continuations.
    public func collectionTracks(browseId: String) async -> YTResult<[Track]> {
        let page: YTResult<PlaylistPage>
        if browseId.hasPrefix("UC") || browseId.hasPrefix("MPLAUC") {
            page = await artist(browseId: browseId).map { p in
                PlaylistPage(playlist: DomainPlaylist(id: YTSource.id(browseId), title: p.artist.name,
                                                      author: p.artist.subtitle, artwork: p.artist.artwork),
                             tracks: p.topTracks)
            }
        } else if browseId.hasPrefix("MPRE") {
            page = await album(browseId: browseId).map { a in
                PlaylistPage(playlist: DomainPlaylist(id: a.album.id, title: a.album.title,
                                                      author: a.album.artistLine, trackCount: a.tracks.count,
                                                      artwork: a.album.artwork, subtitle: a.album.subtitle),
                             tracks: a.tracks, details: a.details, description: a.description, next: a.next)
            }
        } else {
            page = await playlist(playlistId: browseId)
        }
        guard case .success(let first) = page else {
            if case .failure(let error) = page { return .failure(error) }
            return .failure(.server(nil))
        }
        return .success(await allTracks(from: first.tracks, next: first.next))
    }

    private func allTracks(from start: [Track], next startNext: PageToken?) async -> [Track] {
        var tracks = start
        var next = startNext
        var pages = 0
        while pages < Self.maxPlaylistPages, let token = next, let continuation = YTMapping.continuation(token) {
            let more = await tracksMore(continuation: continuation)
            guard case .success(let rest) = more else { break }
            tracks.append(contentsOf: rest.items)
            next = rest.next
            pages += 1
        }
        return tracks
    }

    /// More of an album's or playlist's tracks.
    public func tracksMore(continuation: YTContinuation) async -> YTResult<DomainPage<Track>> {
        await client.browse(browseId: "", continuation: continuation).map { json in
            let page = YTMusicParser.songsContinuation(json)
            return DomainPage(items: page.items.map(YTMapping.track), next: YTMapping.token(page.continuation))
        }
    }

    public func artist(browseId: String) async -> YTResult<ArtistPage> {
        await client.browse(browseId: browseId).flatMap { json in
            guard let page = YTMusicParser.artist(json) else { return .failure(.server(nil)) }
            return .success(YTMapping.artistPage(page, browseId: browseId))
        }
    }

    // MARK: Search

    /// Everything that matches, or only what a `filter` from an earlier answer keeps (Songs, Albums…).
    public func search(query: String, filter: YTSearchFilter? = nil) async -> YTResult<SearchResults> {
        let result = await client.search(query: query, params: filter?.params).map { YTMusicParser.search($0) }
        switch result {
        case .failure(let error): return .failure(error)
        case .success(let page): return .success(YTMapping.search(await timed(page)))
        }
    }
    public func searchMore(query: String, filter: YTSearchFilter? = nil,
                           continuation: YTContinuation) async -> YTResult<DomainPage<MediaEntity>> {
        let result = await client.search(query: query, params: filter?.params, continuation: continuation).map {
            YTMusicParser.searchContinuation($0)
        }
        switch result {
        case .failure(let error): return .failure(error)
        case .success(let page):
            let items = await withTimedLengths(page.items)
            return .success(DomainPage(items: items.map(YTMapping.entity), next: YTMapping.token(page.continuation)))
        }
    }

    /// Songs alone for `query`, in the order the Songs filter selects.
    public func searchSongs(query: String) async -> YTResult<SearchResults> {
        let params = YTSearchFilters.songs([])
        return await client.search(query: query, params: params).map { YTMapping.search(YTMusicParser.search($0)) }
    }

    public func searchSongsMore(query: String, continuation: YTContinuation) async -> YTResult<DomainPage<MediaEntity>> {
        let result = await client.search(query: query, continuation: continuation).map { json in
            YTMusicParser.searchContinuation(json, hint: .song)
        }
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let page):
            let items = await withTimedLengths(page.items)
            return .success(DomainPage(items: items.map(YTMapping.entity), next: YTMapping.token(page.continuation)))
        }
    }

    /// `items` with every song's length: a search's mixed answer gives one only to its top result's
    /// own songs, so the others' are asked of a queue, all at once, and matched by id.
    private func timed(_ page: YTSearchPage) async -> YTSearchPage {
        let items = await withTimedLengths(page.items)
        return YTSearchPage(items: items, filters: page.filters, continuation: page.continuation, noResults: page.noResults)
    }

    private func withTimedLengths(_ items: [YTItem]) async -> [YTItem] {
        let missing = items.compactMap { item -> String? in
            if case .song(let s) = item, s.durationMs == nil { return s.videoId }
            return nil
        }
        var unique: [String] = []
        for id in missing where !unique.contains(id) { unique.append(id) }
        if unique.isEmpty { return items }
        var lengths: [String: Int64] = [:]
        var index = 0
        while index < unique.count {
            let chunk = Array(unique[index..<min(index + Self.queueAtOnce, unique.count)])
            if case .success(let json) = await client.queue(videoIds: chunk) {
                for (k, v) in YTMusicParser.lengths(json) { lengths[k] = v }
            }
            index += Self.queueAtOnce
        }
        if lengths.isEmpty { return items }
        return items.map { item -> YTItem in
            if case .song(let s) = item, s.durationMs == nil, let ms = lengths[s.videoId] {
                return .song(YTSong(videoId: s.videoId, title: s.title, artists: s.artists, album: s.album,
                                    durationMs: ms, thumbnails: s.thumbnails, explicit: s.explicit,
                                    kind: s.kind, subtitle: s.subtitle, plays: s.plays,
                                    playlistId: s.playlistId, playParams: s.playParams, setVideoId: s.setVideoId,
                                    playable: s.playable, trackNumber: s.trackNumber, year: s.year))
            }
            return item
        }
    }

    public func suggestions(input: String) async -> YTResult<Suggestions> {
        await client.searchSuggestions(input: input).map { YTMapping.suggestions(YTMusicParser.suggestions($0)) }
    }

    // MARK: Playing

    /// The queue that follows a song (or a playlist, a radio), and where its lyrics and related music are.
    public func upNext(target: YTWatchTarget) async -> YTResult<UpNext> {
        await client.next(videoId: target.videoId, playlistId: target.playlistId, params: target.params)
            .map { YTMapping.upNext(YTMusicParser.upNext($0)) }
    }

    /// The song each music video in `playlistId`'s queue stands for, where YouTube Music pairs them.
    public func songVersionsIn(playlistId: String) async -> YTResult<[String: YTSong]> {
        await client.next(videoId: nil, playlistId: playlistId).map { YTMusicParser.songVersions($0) }
    }

    public func upNextMore(target: YTWatchTarget, continuation: YTContinuation) async -> YTResult<DomainPage<Track>> {
        await client.next(videoId: target.videoId, playlistId: target.playlistId, params: target.params,
                          continuation: continuation).map { json in
            let page = YTMusicParser.upNextContinuation(json)
            return DomainPage(items: page.items.map(YTMapping.track), next: YTMapping.token(page.continuation))
        }
    }

    /// A song's plain lyrics, from `UpNext.lyrics`; nil when the song has none.
    public func lyricsText(destination: Destination) async -> YTResult<LyricsText?> {
        await client.browse(browseId: destination.key, params: destination.params).map { json in
            YTMusicParser.lyrics(json).map(YTMapping.lyrics)
        }
    }

    /// "You might also like", "Recommended playlists", "Similar artists" for a song.
    public func related(destination: Destination) async -> YTResult<[FeedSection]> {
        await browse(destination).map { $0.sections }
    }

    // MARK: The signed-in account

    public func account() async -> YTResult<ListenerAccount> {
        await client.accountMenu().flatMap { json in
            guard let account = YTMusicParser.account(json) else { return .failure(.server(nil)) }
            return .success(YTMapping.account(account))
        }
    }

    /// One of the library's tabs: `libraryPlaylists`, `libraryAlbums`, `libraryArtists`, `librarySongs`.
    public func library(browseId: String) async -> YTResult<DomainPage<MediaEntity>> {
        await client.browse(browseId: browseId).map { json in
            let page = YTMusicParser.library(json)
            return DomainPage(items: page.items.map(YTMapping.entity), next: YTMapping.token(page.continuation))
        }
    }

    public func libraryMore(continuation: YTContinuation) async -> YTResult<DomainPage<MediaEntity>> {
        await client.browse(browseId: "", continuation: continuation).map { json in
            let page = YTMusicParser.libraryContinuation(json)
            return DomainPage(items: page.items.map(YTMapping.entity), next: YTMapping.token(page.continuation))
        }
    }

    public func likedSongs() async -> YTResult<PlaylistPage> {
        await playlist(playlistId: Self.likedPlaylist)
    }

    public func historyFeed() async -> YTResult<[HistoryEntry]> {
        await client.browse(browseId: Self.history).map { YTMapping.history(YTMusicParser.history($0)) }
    }

    public func like(videoId: String, liked: Bool) async -> YTResult<Bool> {
        await client.like(videoId: videoId, liked: liked).map { _ in true }
    }

    // MARK: Changing the account's own playlists

    /// A playlist whole: every page of it. Fails rather than answer with part of it.
    public func playlistWhole(playlistId: String) async -> YTResult<PlaylistPage> {
        guard case .success(let collection) = await playlist(playlistId: playlistId) else {
            return .failure(.server(nil))
        }
        var all = collection.tracks
        var next = YTMapping.continuation(collection.next)
        var pages = 0
        while let token = next {
            pages += 1
            if pages > Self.maxPages { return .failure(.server(nil)) }
            switch await tracksMore(continuation: token) {
            case .failure(let error):
                return .failure(error)
            case .success(let more):
                all += more.items
                next = YTMapping.continuation(more.next)
            }
        }
        return .success(PlaylistPage(playlist: collection.playlist, tracks: all,
                                     details: collection.details, description: collection.description,
                                     next: nil, editable: collection.editable))
    }

    /// A private playlist in the account holding `videoIds`: its id.
    public func createPlaylist(title: String, description: String? = nil, videoIds: [String] = []) async -> YTResult<String> {
        await client.createPlaylist(title: title, description: description, privacy: Self.privateStatus, videoIds: videoIds)
            .flatMap { json in
                guard let id = YTMusicParser.createdPlaylist(json) else { return .failure(.server(nil)) }
                return .success(id)
            }
    }

    /// Adds `videoIds` at the end of `playlistId`, none that it holds already.
    public func addToPlaylist(playlistId: String, videoIds: [String]) async -> YTResult<Bool> {
        await edit(playlistId, videoIds.map { ["action": "ACTION_ADD_VIDEO", "addedVideoId": $0, "dedupeOption": "DEDUPE_OPTION_SKIP"] })
    }

    /// Takes entries out of `playlistId`: each a song's video id and its entry's own id there.
    public func removeFromPlaylist(playlistId: String, entries: [(String, String)]) async -> YTResult<Bool> {
        await edit(playlistId, entries.map { ["action": "ACTION_REMOVE_VIDEO", "removedVideoId": $0.0, "setVideoId": $0.1] })
    }

    public func renamePlaylist(playlistId: String, title: String) async -> YTResult<Bool> {
        await edit(playlistId, [["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": title]])
    }

    public func deletePlaylist(playlistId: String) async -> YTResult<Bool> {
        let id = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        return await client.deletePlaylist(playlistId: id).map { _ in true }
    }

    private func edit(_ playlistId: String, _ actions: [[String: Any]]) async -> YTResult<Bool> {
        let id = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        // A hundred changes at a time, as the page's own editor sends a long list of them.
        var index = 0
        while index < actions.count {
            let chunk = Array(actions[index..<min(index + Self.editsAtOnce, actions.count)])
            switch await client.editPlaylist(playlistId: id, actions: chunk) {
            case .failure(let error):
                return .failure(error)
            case .success(let json):
                if !YTMusicParser.edited(json) { return .failure(.server(nil)) }
            }
            index += Self.editsAtOnce
        }
        return .success(true)
    }
}
