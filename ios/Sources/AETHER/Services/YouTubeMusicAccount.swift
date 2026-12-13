// YouTubeMusicAccount.swift — port of AETHER's existing Android YouTube Music account/catalogue path.
// Uses the same website session and WEB_REMIX requests as the Android source; not a public Google OAuth API.
// GPL-3.0 — AETHER.

import Combine
import Foundation
import UIKit

struct YouTubePlaylistVideo: Identifiable, Hashable {
    let id: String
    let title: String
    let channelTitle: String
    let artworkURL: URL?
    let playlistEntryID: String?

    init(id: String, title: String, channelTitle: String, artworkURL: URL?, playlistEntryID: String? = nil) {
        self.id = id
        self.title = title
        self.channelTitle = channelTitle
        self.artworkURL = artworkURL
        self.playlistEntryID = playlistEntryID
    }
}

struct YouTubePlaylist: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let itemCount: Int?
    let artworkURL: URL?
}

struct YouTubeMusicHomeItem: Identifiable, Hashable {
    enum Kind: Hashable { case video, collection }
    let id: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let kind: Kind
}

struct YouTubeMusicHomeShelf: Identifiable, Hashable {
    let id: String
    let title: String
    let items: [YouTubeMusicHomeItem]
}

@MainActor
final class YouTubeMusicAccount: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var playlists: [YouTubePlaylist] = []
    @Published private(set) var selectedPlaylistID: String?
    @Published private(set) var videosByPlaylist: [String: [YouTubePlaylistVideo]] = [:]
    @Published private(set) var loadingPlaylistIDs: Set<String> = []
    @Published private(set) var playlistErrors: [String: String] = [:]
    @Published private(set) var searchResults: [YouTubePlaylistVideo] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchError: String?
    @Published private(set) var homeShelves: [YouTubeMusicHomeShelf] = []
    @Published private(set) var isLoadingHome = false
    @Published private(set) var homeError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let store = YouTubeMusicSessionStore()
    private let client = YouTubeMusicClient()

    func restoreSession() async {
        guard store.load() != nil else { return }
        isConnected = true
        await refreshPlaylists()
        await refreshHome()
    }

    func signIn(cookieHeader: String) async {
        guard YouTubeMusicWebSession.parse(cookieHeader) != nil else {
            errorMessage = "YouTube Music sign-in did not return a usable session. Please try again."
            return
        }
        store.save(cookieHeader: cookieHeader)
        isConnected = true
        errorMessage = nil
        await refreshPlaylists()
        await refreshHome()
    }

    func disconnect() {
        store.delete()
        isConnected = false
        playlists = []
        selectedPlaylistID = nil
        videosByPlaylist = [:]
        playlistErrors = [:]
        searchResults = []
        searchError = nil
        homeShelves = []
        homeError = nil
        errorMessage = nil
    }

    func search(_ query: String) async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { searchResults = []; searchError = nil; return }
        guard let session = store.load() else {
            searchResults = []
            searchError = "Sign in to search YouTube Music."
            return
        }
        isSearching = true
        searchError = nil
        defer { isSearching = false }
        do {
            searchResults = try await client.searchVideos(query: term, session: session)
        } catch {
            searchError = error.localizedDescription
            if client.isUnauthorized(error) { disconnect() }
        }
    }

    func refreshPlaylists() async {
        guard let session = store.load() else {
            isConnected = false
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            playlists = try await client.fetchPlaylists(session: session)
            videosByPlaylist = [:]
            playlistErrors = [:]
            selectedPlaylistID = nil
            isConnected = true
        } catch {
            errorMessage = error.localizedDescription
            if client.isUnauthorized(error) { disconnect() }
        }
    }

    func refreshHome() async {
        guard let session = store.load() else {
            homeShelves = []
            homeError = "Sign in to load your personalized YouTube Music home."
            return
        }
        isLoadingHome = true
        homeError = nil
        defer { isLoadingHome = false }
        do {
            homeShelves = try await client.fetchHome(session: session)
        } catch {
            homeError = error.localizedDescription
            if client.isUnauthorized(error) { disconnect() }
        }
    }

    func createPlaylist(title: String) async {
        guard let session = store.load() else { errorMessage = "Sign in to manage playlists."; return }
        do {
            _ = try await client.createPlaylist(title: title, session: session)
            await refreshPlaylists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func renamePlaylist(_ playlist: YouTubePlaylist, title: String) async {
        guard let session = store.load() else { return }
        do {
            try await client.editPlaylist(playlistID: playlist.id, actions: [["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": title]], session: session)
            await refreshPlaylists()
        } catch { errorMessage = error.localizedDescription }
    }

    func deletePlaylist(_ playlist: YouTubePlaylist) async {
        guard let session = store.load() else { return }
        do {
            try await client.deletePlaylist(playlistID: playlist.id, session: session)
            await refreshPlaylists()
        } catch { errorMessage = error.localizedDescription }
    }

    func add(_ video: YouTubePlaylistVideo, to playlist: YouTubePlaylist) async {
        guard let session = store.load() else { return }
        do {
            try await client.editPlaylist(playlistID: playlist.id, actions: [["action": "ACTION_ADD_VIDEO", "addedVideoId": video.id, "dedupeOption": "DEDUPE_OPTION_SKIP"]], session: session)
            videosByPlaylist[playlist.id] = nil
            if selectedPlaylistID == playlist.id { await loadPlaylist(playlist) }
        } catch { errorMessage = error.localizedDescription }
    }

    func remove(_ video: YouTubePlaylistVideo, from playlist: YouTubePlaylist) async {
        guard let session = store.load(), let entry = video.playlistEntryID else { return }
        do {
            try await client.editPlaylist(playlistID: playlist.id, actions: [["action": "ACTION_REMOVE_VIDEO", "removedVideoId": video.id, "setVideoId": entry]], session: session)
            videosByPlaylist[playlist.id] = nil
            if selectedPlaylistID == playlist.id { await loadPlaylist(playlist) }
        } catch { errorMessage = error.localizedDescription }
    }

    func togglePlaylist(_ playlist: YouTubePlaylist) async {
        if selectedPlaylistID == playlist.id {
            selectedPlaylistID = nil
        } else {
            selectedPlaylistID = playlist.id
            await loadPlaylist(playlist)
        }
    }

    func loadPlaylist(_ playlist: YouTubePlaylist) async {
        guard videosByPlaylist[playlist.id] == nil,
              !loadingPlaylistIDs.contains(playlist.id),
              let session = store.load() else { return }
        loadingPlaylistIDs.insert(playlist.id)
        playlistErrors[playlist.id] = nil
        defer { loadingPlaylistIDs.remove(playlist.id) }
        do {
            videosByPlaylist[playlist.id] = try await client.fetchVideos(playlistID: playlist.id, session: session)
        } catch {
            playlistErrors[playlist.id] = error.localizedDescription
        }
    }

    func fetchVideos(for item: YouTubeMusicHomeItem) async -> [YouTubePlaylistVideo] {
        guard let session = store.load() else {
            errorMessage = "Sign in to load this YouTube Music collection."
            return []
        }
        do { return try await client.fetchVideos(browseID: item.id, session: session) }
        catch {
            errorMessage = error.localizedDescription
            if client.isUnauthorized(error) { disconnect() }
            return []
        }
    }

    func openInYouTubeMusic(_ playlist: YouTubePlaylist) {
        open("https://music.youtube.com/playlist", query: [URLQueryItem(name: "list", value: playlist.id)])
    }

    func openInYouTubeMusic(_ video: YouTubePlaylistVideo) {
        open("https://music.youtube.com/watch", query: [URLQueryItem(name: "v", value: video.id)])
    }

    func openInYouTubeMusic(_ item: YouTubeMusicHomeItem) {
        switch item.kind {
        case .video:
            open("https://music.youtube.com/watch", query: [URLQueryItem(name: "v", value: item.id)])
        case .collection:
            guard let encoded = item.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "https://music.youtube.com/browse/\(encoded)") else { return }
            UIApplication.shared.open(url)
        }
    }

    private func open(_ base: String, query: [URLQueryItem]) {
        var components = URLComponents(string: base)
        components?.queryItems = query
        if let url = components?.url { UIApplication.shared.open(url) }
    }
}

/// Narrow port of AETHER's Android WEB_REMIX client for account playlists and playlist contents.
/// Requests are read-only here; stream resolution and playback are separate migration phases.
private final class YouTubeMusicClient {
    private struct PageConfig {
        let version: String
        let visitorData: String?
        let region: String?
    }

    private let origin = "https://music.youtube.com"
    private let urlSession = URLSession.shared
    private var cachedConfig: PageConfig?

    func fetchPlaylists(session: YouTubeMusicWebSession) async throws -> [YouTubePlaylist] {
        var data = try await browse(browseID: "FEmusic_liked_playlists", session: session)
        var all: [YouTubePlaylist] = []
        var pages = 0
        while pages < 20 {
            all.append(contentsOf: Self.parsePlaylists(data))
            guard let token = Self.continuation(data) else { break }
            data = try await browse(continuation: token, session: session)
            pages += 1
        }
        return all.reduce(into: [YouTubePlaylist]()) { result, playlist in
            if !result.contains(where: { $0.id == playlist.id }) { result.append(playlist) }
        }
    }

    func fetchVideos(playlistID: String, session: YouTubeMusicWebSession) async throws -> [YouTubePlaylistVideo] {
        try await fetchVideos(browseID: "VL\(playlistID)", session: session)
    }

    func fetchVideos(browseID: String, session: YouTubeMusicWebSession) async throws -> [YouTubePlaylistVideo] {
        var data = try await browse(browseID: browseID, session: session)
        var all: [YouTubePlaylistVideo] = []
        var pages = 0
        while pages < 20 {
            all.append(contentsOf: Self.parseVideos(data))
            guard let token = Self.continuation(data) else { break }
            data = try await browse(continuation: token, session: session)
            pages += 1
        }
        return all
    }

    func fetchHome(session: YouTubeMusicWebSession) async throws -> [YouTubeMusicHomeShelf] {
        let json = try await browse(browseID: "FEmusic_home", session: session)
        return Self.parseHome(json)
    }

    func createPlaylist(title: String, session: YouTubeMusicWebSession) async throws -> String? {
        let json = try await mutate("playlist/create", payload: ["title": title, "description": "", "privacyStatus": "PRIVATE"], session: session)
        return Self.firstObject(for: "playlistId", in: json)?["playlistId"] as? String
            ?? Self.firstObject(for: "playlistId", in: json)?["browseId"] as? String
    }

    func editPlaylist(playlistID: String, actions: [[String: Any]], session: YouTubeMusicWebSession) async throws {
        _ = try await mutate("browse/edit_playlist", payload: ["playlistId": playlistID, "actions": actions], session: session)
    }

    func deletePlaylist(playlistID: String, session: YouTubeMusicWebSession) async throws {
        _ = try await mutate("playlist/delete", payload: ["playlistId": playlistID], session: session)
    }

    private func mutate(_ endpoint: String, payload: [String: Any], session: YouTubeMusicWebSession) async throws -> Any {
        let config = try await pageConfig(session: session)
        let url = URL(string: "\(origin)/youtubei/v1/\(endpoint)?prettyPrint=false")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("67", forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(config.version, forHTTPHeaderField: "X-Youtube-Client-Version")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        if let visitor = config.visitorData { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue(session.authorization(nowSeconds: Int64(Date().timeIntervalSince1970)), forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        var body = payload
        body["context"] = ["client": ["clientName": "WEB_REMIX", "clientVersion": config.version,
                                        "hl": "en", "gl": config.region ?? Locale.current.region?.identifier ?? "US"]]
        if let visitor = config.visitorData,
           var context = body["context"] as? [String: Any],
           var client = context["client"] as? [String: Any] {
            client["visitorData"] = visitor
            context["client"] = client
            body["context"] = context
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 { throw ClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.server(http.statusCode) }
        do { return try JSONSerialization.jsonObject(with: data) }
        catch { throw ClientError.badResponse }
    }

    func searchVideos(query: String, session: YouTubeMusicWebSession) async throws -> [YouTubePlaylistVideo] {
        let config = try await pageConfig(session: session)
        let url = URL(string: "\(origin)/youtubei/v1/search?prettyPrint=false")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("67", forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(config.version, forHTTPHeaderField: "X-Youtube-Client-Version")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        if let visitor = config.visitorData { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue(session.authorization(nowSeconds: Int64(Date().timeIntervalSince1970)), forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": config.version,
                                     "hl": "en", "gl": config.region ?? Locale.current.region?.identifier ?? "US"]
        if let visitor = config.visitorData { client["visitorData"] = visitor }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["context": ["client": client, "user": [:]], "query": query])
        let (body, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 { throw ClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.server(http.statusCode) }
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: body) }
        catch { throw ClientError.badResponse }
        return Self.parseVideos(json)
    }

    private func browse(browseID: String? = nil, continuation: String? = nil,
                       session: YouTubeMusicWebSession) async throws -> Any {
        let config = try await pageConfig(session: session)
        guard var components = URLComponents(string: "\(origin)/youtubei/v1/browse") else {
            throw ClientError.badResponse
        }
        components.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]
        guard let url = components.url else { throw ClientError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("\(origin)", forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("67", forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(config.version, forHTTPHeaderField: "X-Youtube-Client-Version")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        if let visitor = config.visitorData { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue(session.authorization(nowSeconds: Int64(Date().timeIntervalSince1970)), forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")

        var client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": config.version,
            "hl": "en",
            "gl": config.region ?? Locale.current.region?.identifier ?? "US"
        ]
        if let visitor = config.visitorData { client["visitorData"] = visitor }
        var payload: [String: Any] = ["context": ["client": client, "user": [:]]]
        if let browseID { payload["browseId"] = browseID }
        if let continuation { payload["continuation"] = continuation }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (body, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 { throw ClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.server(http.statusCode) }
        do { return try JSONSerialization.jsonObject(with: body) }
        catch { throw ClientError.badResponse }
    }

    func isUnauthorized(_ error: Error) -> Bool { (error as? ClientError) == .unauthorized }

    private func pageConfig(session: YouTubeMusicWebSession) async throws -> PageConfig {
        if let cachedConfig { return cachedConfig }
        var request = URLRequest(url: URL(string: "\(origin)/")!)
        request.timeoutInterval = 25
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8),
              let version = Self.capture(#""INNERTUBE_CLIENT_VERSION"\s*:\s*"([0-9][0-9.]{4,40})""#, in: html) else {
            throw ClientError.pageConfig
        }
        cachedConfig = PageConfig(
            version: version,
            visitorData: Self.capture(#""VISITOR_DATA"\s*:\s*"([A-Za-z0-9%_=\-]{8,2000})""#, in: html),
            region: Self.capture(#""INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Za-z]{2})""#, in: html)
        )
        return cachedConfig!
    }

    private static func parseHome(_ json: Any) -> [YouTubeMusicHomeShelf] {
        let section = firstObject(for: "sectionListRenderer", in: json)
            ?? firstObject(for: "sectionListContinuation", in: json)
        let blocks = section?["contents"] as? [Any] ?? []
        return blocks.compactMap { block -> YouTubeMusicHomeShelf? in
            let candidates = ["musicCarouselShelfRenderer", "musicImmersiveCarouselShelfRenderer", "musicShelfRenderer", "gridRenderer"]
            guard let name = candidates.first(where: { firstObject(for: $0, in: block) != nil }),
                  let renderer = firstObject(for: name, in: block) else { return nil }
            let header = firstObject(for: "musicCarouselShelfBasicHeaderRenderer", in: renderer)
                ?? firstObject(for: "musicCarouselShelfHeaderRenderer", in: renderer)
            let title = text(header?["title"] ?? renderer["title"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let entries = (renderer["contents"] as? [Any]) ?? (renderer["items"] as? [Any]) ?? []
            let items = entries.compactMap(parseHomeItem)
            guard !items.isEmpty else { return nil }
            return YouTubeMusicHomeShelf(id: "\(title)-\(items.first?.id ?? UUID().uuidString)", title: title, items: items)
        }
    }

    private static func parseHomeItem(_ entry: Any) -> YouTubeMusicHomeItem? {
        if let video = parseVideos(["contents": [entry]]).first {
            return YouTubeMusicHomeItem(id: video.id, title: video.title, subtitle: video.channelTitle,
                                        artworkURL: video.artworkURL, kind: .video)
        }
        guard let row = firstObject(for: "musicTwoRowItemRenderer", in: entry) else { return nil }
        guard let title = text(row["title"])?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        let browse = firstObject(for: "browseEndpoint", in: row)
        guard let browseID = browse?["browseId"] as? String else { return nil }
        let subtitle = text(row["subtitle"]) ?? "YouTube Music"
        return YouTubeMusicHomeItem(id: browseID, title: title, subtitle: subtitle,
                                    artworkURL: thumbnailURL(row), kind: .collection)
    }

    private static func parsePlaylists(_ json: Any) -> [YouTubePlaylist] {
        let grid = firstObject(for: "gridRenderer", in: json) ?? (json as? [String: Any] ?? [:])
        let entries = grid["items"] as? [Any] ?? []
        let renderers = entries.compactMap { $0 as? [String: Any] }
        return renderers.compactMap { wrapper in
            guard let row = wrapper["musicTwoRowItemRenderer"] as? [String: Any] else { return nil }
            let title = text(row["title"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let title, !title.isEmpty else { return nil }
            guard let browse = firstObject(for: "browseEndpoint", in: row),
                  let browseID = browse["browseId"] as? String else { return nil }
            let id = browseID.hasPrefix("VL") ? String(browseID.dropFirst(2)) : browseID
            let subtitle = text(row["subtitle"]) ?? "YouTube Music playlist"
            let count = subtitle.split(separator: "·").compactMap { fragment in
                Int(fragment.filter { $0.isNumber || $0 == "," }.replacingOccurrences(of: ",", with: ""))
            }.first
            return YouTubePlaylist(id: id, title: title, subtitle: subtitle, itemCount: count,
                                   artworkURL: thumbnailURL(row))
        }
    }

    private static func parseVideos(_ json: Any) -> [YouTubePlaylistVideo] {
        let rows = allObjects(for: "musicResponsiveListItemRenderer", in: json)
        return rows.compactMap { row -> YouTubePlaylistVideo? in
            let columns = row["flexColumns"] as? [Any] ?? []
            let title = columns.first.flatMap { column -> String? in
                guard let column = column as? [String: Any] else { return nil }
                return text(column["musicResponsiveListItemFlexColumnRenderer"])
            }?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let title, !title.isEmpty else { return nil }
            let id = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String
                ?? firstObject(for: "watchEndpoint", in: row)?["videoId"] as? String
            guard let id, !id.isEmpty else { return nil }
            let channel = (columns.dropFirst().first as? [String: Any])
                .flatMap { text($0["musicResponsiveListItemFlexColumnRenderer"]) } ?? "YouTube Music"
            let entryID = (row["playlistItemData"] as? [String: Any])?["playlistSetVideoId"] as? String
            return YouTubePlaylistVideo(id: id, title: title, channelTitle: channel,
                                         artworkURL: thumbnailURL(row), playlistEntryID: entryID)
        }
    }

    private static func thumbnailURL(_ value: Any) -> URL? {
        guard let renderer = firstObject(for: "musicThumbnailRenderer", in: value),
              let thumbnail = renderer["thumbnail"] as? [String: Any],
              let sizes = thumbnail["thumbnails"] as? [[String: Any]],
              let url = sizes.last?["url"] as? String else { return nil }
        return URL(string: url)
    }

    private static func text(_ value: Any?) -> String? {
        guard let object = value as? [String: Any] else { return nil }
        if let simple = object["simpleText"] as? String { return simple }
        if let runs = object["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        if let textObject = object["text"] as? [String: Any] { return text(textObject) }
        return nil
    }

    private static func firstObject(for key: String, in value: Any, depth: Int = 0) -> [String: Any]? {
        guard depth < 64 else { return nil }
        if let object = value as? [String: Any] {
            if let result = object[key] as? [String: Any] { return result }
            for child in object.values {
                if let result = firstObject(for: key, in: child, depth: depth + 1) { return result }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let result = firstObject(for: key, in: child, depth: depth + 1) { return result }
            }
        }
        return nil
    }

    private static func allObjects(for key: String, in value: Any, depth: Int = 0) -> [[String: Any]] {
        guard depth < 64 else { return [] }
        var found: [[String: Any]] = []
        if let object = value as? [String: Any] {
            if let result = object[key] as? [String: Any] { found.append(result) }
            for child in object.values { found.append(contentsOf: allObjects(for: key, in: child, depth: depth + 1)) }
        } else if let array = value as? [Any] {
            for child in array { found.append(contentsOf: allObjects(for: key, in: child, depth: depth + 1)) }
        }
        return found
    }

    private static func continuation(_ value: Any) -> String? {
        if let data = firstObject(for: "nextContinuationData", in: value) {
            return data["continuation"] as? String
        }
        if let data = firstObject(for: "nextRadioContinuationData", in: value) {
            return data["continuation"] as? String
        }
        return nil
    }

    private static func capture(_ pattern: String, in text: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private enum ClientError: LocalizedError, Equatable {
        case badResponse, pageConfig, unauthorized, server(Int)
        var errorDescription: String? {
            switch self {
            case .badResponse: return "YouTube Music returned an unreadable response."
            case .pageConfig: return "Could not load the YouTube Music web client configuration."
            case .unauthorized: return "Your YouTube Music sign-in has expired. Sign in again."
            case .server(let code): return "YouTube Music request failed (HTTP \(code))."
            }
        }
    }
}
