// YouTubeMusicAccount.swift — Official YouTube account metadata integration.
// This integration reads YouTube account playlist/video metadata only. It does
// not resolve, download, or play media; playback is handed to the official app.
// GPL-3.0 — AETHER.

import AuthenticationServices
import Combine
import CryptoKit
import Foundation
import Security
import UIKit

struct YouTubePlaylistVideo: Identifiable, Hashable {
    let id: String
    let title: String
    let channelTitle: String
    let thumbnails: YouTubePlaylist.Thumbnails?

    var artworkURL: URL? {
        [thumbnails?.maxres?.url, thumbnails?.high?.url,
         thumbnails?.medium?.url, thumbnails?.defaultImage?.url]
            .compactMap { $0 }
            .compactMap(URL.init(string:))
            .first
    }
}

struct YouTubePlaylist: Identifiable, Decodable, Hashable {
    let id: String
    let snippet: Snippet
    let contentDetails: ContentDetails

    var title: String { snippet.title }
    var subtitle: String { snippet.channelTitle }
    var itemCount: Int { contentDetails.itemCount }
    var artworkURL: URL? {
        [snippet.thumbnails.maxres?.url, snippet.thumbnails.high?.url,
         snippet.thumbnails.medium?.url, snippet.thumbnails.defaultImage?.url]
            .compactMap { $0 }
            .compactMap(URL.init(string:))
            .first
    }

    struct Snippet: Decodable, Hashable {
        let title: String
        let channelTitle: String
        let thumbnails: Thumbnails
    }
    struct Thumbnails: Decodable, Hashable {
        let `defaultImage`: Thumbnail?
        let medium: Thumbnail?
        let high: Thumbnail?
        let maxres: Thumbnail?

        enum CodingKeys: String, CodingKey {
            case defaultImage = "default"
            case medium, high, maxres
        }
    }
    struct Thumbnail: Decodable, Hashable { let url: String }
    struct ContentDetails: Decodable, Hashable { let itemCount: Int }
}

@MainActor
final class YouTubeMusicAccount: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var accountEmail: String?
    @Published private(set) var playlists: [YouTubePlaylist] = []
    @Published private(set) var selectedPlaylistID: String?
    @Published private(set) var videosByPlaylist: [String: [YouTubePlaylistVideo]] = [:]
    @Published private(set) var loadingPlaylistIDs: Set<String> = []
    @Published private(set) var playlistErrors: [String: String] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let clientID = (Bundle.main.object(forInfoDictionaryKey: "YouTubeOAuthClientID") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    private let callbackScheme = (Bundle.main.object(forInfoDictionaryKey: "YouTubeOAuthURLScheme") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    private let tokenStore = YouTubeRefreshTokenStore()
    private let session = URLSession.shared
    private let authSession = YouTubeOAuthSession()

    var isConfigured: Bool {
        clientID.hasSuffix(".apps.googleusercontent.com")
            && callbackScheme.hasPrefix("com.googleusercontent.apps.")
            && !callbackScheme.contains("YOUR_")
    }

    func restoreSession() async {
        guard isConfigured, tokenStore.read() != nil else { return }
        do {
            try await refreshAccount()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func connect(from window: UIWindow) async {
        guard isConfigured else {
            errorMessage = "Add a Google OAuth iOS client ID and its reversed URL scheme to the app build settings first."
            return
        }
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let verifier = Self.randomURLSafeString(count: 64)
            let state = Self.randomURLSafeString(count: 32)
            let authorizeURL = try makeAuthorizeURL(verifier: verifier, state: state)
            let callback = try await authSession.authorize(
                url: authorizeURL, callbackScheme: callbackScheme, window: window
            )
            guard let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
                  components.queryItems?.first(where: { $0.name == "state" })?.value == state else {
                throw AccountError.invalidOAuthResponse
            }
            if let providerError = components.queryItems?.first(where: { $0.name == "error" })?.value {
                throw AccountError.provider(providerError)
            }
            guard let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                throw AccountError.invalidOAuthResponse
            }
            let tokens = try await exchangeCode(code, verifier: verifier)
            guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else {
                throw AccountError.missingRefreshToken
            }
            tokenStore.save(refreshToken)
            isConnected = true
            try await refreshAccount(accessToken: tokens.accessToken)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() {
        tokenStore.delete()
        isConnected = false
        accountEmail = nil
        playlists = []
        selectedPlaylistID = nil
        videosByPlaylist = [:]
        playlistErrors = [:]
        errorMessage = nil
    }

    func refreshPlaylists() async {
        guard tokenStore.read() != nil else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let accessToken = try await freshAccessToken()
            playlists = try await fetchPlaylists(accessToken: accessToken)
            videosByPlaylist = [:]
            playlistErrors = [:]
            selectedPlaylistID = nil
            isConnected = true
        } catch {
            errorMessage = error.localizedDescription
        }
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
              !loadingPlaylistIDs.contains(playlist.id) else { return }
        loadingPlaylistIDs.insert(playlist.id)
        playlistErrors[playlist.id] = nil
        defer { loadingPlaylistIDs.remove(playlist.id) }
        do {
            let accessToken = try await freshAccessToken()
            videosByPlaylist[playlist.id] = try await fetchPlaylistVideos(
                playlistID: playlist.id, accessToken: accessToken
            )
        } catch {
            playlistErrors[playlist.id] = error.localizedDescription
        }
    }

    func openInYouTubeMusic(_ playlist: YouTubePlaylist) {
        var components = URLComponents(string: "https://music.youtube.com/playlist")
        components?.queryItems = [URLQueryItem(name: "list", value: playlist.id)]
        if let url = components?.url { UIApplication.shared.open(url) }
    }

    func openInYouTubeMusic(_ video: YouTubePlaylistVideo) {
        var components = URLComponents(string: "https://music.youtube.com/watch")
        components?.queryItems = [URLQueryItem(name: "v", value: video.id)]
        if let url = components?.url { UIApplication.shared.open(url) }
    }

    private func refreshAccount(accessToken: String? = nil) async throws {
        let bearer: String
        if let accessToken {
            bearer = accessToken
        } else {
            bearer = try await freshAccessToken()
        }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/oauth2/v3/userinfo")!)
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try Self.validate(response, data: data)
        let profile = try JSONDecoder().decode(UserProfile.self, from: data)
        accountEmail = profile.email
        isConnected = true
        playlists = try await fetchPlaylists(accessToken: bearer)
    }

    private func makeAuthorizeURL(verifier: String, state: String) throws -> URL {
        let redirect = "\(callbackScheme):/oauthredirect"
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email https://www.googleapis.com/auth/youtube.readonly"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: Self.sha256Base64URL(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        guard let url = components.url else { throw AccountError.invalidConfiguration }
        return url
    }

    private func exchangeCode(_ code: String, verifier: String) async throws -> TokenResponse {
        let redirect = "\(callbackScheme):/oauthredirect"
        return try await postForm("https://oauth2.googleapis.com/token", fields: [
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirect
        ])
    }

    private func freshAccessToken() async throws -> String {
        guard let refreshToken = tokenStore.read() else { throw AccountError.notConnected }
        let tokens: TokenResponse = try await postForm("https://oauth2.googleapis.com/token", fields: [
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ])
        return tokens.accessToken
    }

    private func postForm<T: Decodable>(_ endpoint: String, fields: [String: String]) async throws -> T {
        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = fields.keys.sorted().map { URLQueryItem(name: $0, value: fields[$0]) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        try Self.validate(response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func fetchPlaylists(accessToken: String) async throws -> [YouTubePlaylist] {
        var all: [YouTubePlaylist] = []
        var pageToken: String?
        repeat {
            var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/playlists")!
            components.queryItems = [
                URLQueryItem(name: "part", value: "snippet,contentDetails"),
                URLQueryItem(name: "mine", value: "true"),
                URLQueryItem(name: "maxResults", value: "50")
            ]
            if let pageToken { components.queryItems?.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            try Self.validate(response, data: data)
            let page = try JSONDecoder().decode(PlaylistResponse.self, from: data)
            all.append(contentsOf: page.items)
            pageToken = page.nextPageToken
        } while pageToken != nil
        return all
    }

    private func fetchPlaylistVideos(playlistID: String, accessToken: String) async throws -> [YouTubePlaylistVideo] {
        var all: [YouTubePlaylistVideo] = []
        var pageToken: String?
        repeat {
            var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/playlistItems")!
            components.queryItems = [
                URLQueryItem(name: "part", value: "snippet,contentDetails"),
                URLQueryItem(name: "playlistId", value: playlistID),
                URLQueryItem(name: "maxResults", value: "50")
            ]
            if let pageToken { components.queryItems?.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            try Self.validate(response, data: data)
            let page = try JSONDecoder().decode(PlaylistItemsResponse.self, from: data)
            all.append(contentsOf: page.items.compactMap { item in
                guard let id = item.snippet.resourceId?.videoId else { return nil }
                return YouTubePlaylistVideo(
                    id: id,
                    title: item.snippet.title,
                    channelTitle: item.snippet.videoOwnerChannelTitle ?? item.snippet.channelTitle ?? "YouTube",
                    thumbnails: item.snippet.thumbnails
                )
            })
            pageToken = page.nextPageToken
        } while pageToken != nil
        return all
    }

    private static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw AccountError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data).error.message)
            throw AccountError.http(http.statusCode, detail)
        }
    }

    private static func randomURLSafeString(count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func sha256Base64URL(_ value: String) -> String {
        let digest = Data(SHA256.hash(data: Data(value.utf8)))
        return digest.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
        }
    }
    private struct UserProfile: Decodable { let email: String? }
    private struct PlaylistResponse: Decodable {
        let items: [YouTubePlaylist]
        let nextPageToken: String?
    }
    private struct PlaylistItemsResponse: Decodable {
        let items: [PlaylistItem]
        let nextPageToken: String?
    }
    private struct PlaylistItem: Decodable {
        let snippet: Snippet
        struct Snippet: Decodable {
            let title: String
            let channelTitle: String?
            let videoOwnerChannelTitle: String?
            let thumbnails: YouTubePlaylist.Thumbnails?
            let resourceId: ResourceID?
        }
        struct ResourceID: Decodable { let videoId: String? }
    }
    private struct APIErrorEnvelope: Decodable {
        struct APIError: Decodable { let message: String }
        let error: APIError
    }

    private enum AccountError: LocalizedError {
        case invalidConfiguration, invalidOAuthResponse, invalidResponse
        case missingRefreshToken, notConnected, provider(String), http(Int, String?)
        var errorDescription: String? {
            switch self {
            case .invalidConfiguration: return "The Google OAuth configuration is invalid."
            case .invalidOAuthResponse: return "Google sign-in returned an invalid response."
            case .invalidResponse: return "Google returned an invalid response."
            case .missingRefreshToken: return "Google did not return a refresh token. Disconnect the app in Google Account permissions, then try again."
            case .notConnected: return "Connect a Google account first."
            case .provider(let reason): return "Google sign-in could not continue: \(reason)."
            case .http(let code, let detail): return detail.map { "Google API error (\(code)): \($0)" } ?? "Google API error (\(code))."
            }
        }
    }
}

@MainActor
private final class YouTubeOAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var window: UIWindow?

    func authorize(url: URL, callbackScheme: String, window: UIWindow) async throws -> URL {
        self.window = window
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
            let auth = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] (callback: URL?, error: Error?) in
                Task { @MainActor in
                    self?.session = nil
                    self?.window = nil
                    if let callback {
                        continuation.resume(returning: callback)
                    } else if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(throwing: NSError(domain: "AETHER.YouTubeOAuth", code: 1))
                    }
                }
            }
            auth.presentationContextProvider = self
            auth.prefersEphemeralWebBrowserSession = false
            self.session = auth
            if !auth.start() {
                self.session = nil
                self.window = nil
                continuation.resume(throwing: NSError(domain: "AETHER.YouTubeOAuth", code: 2))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window ?? UIWindow()
    }
}

private struct YouTubeRefreshTokenStore {
    private let service = "app.aether.ios.youtube"
    private let account = "refresh-token"

    func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ token: String) {
        let data = Data(token.utf8)
        let query = baseQuery
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(insert as CFDictionary, nil)
    }

    func delete() { SecItemDelete(baseQuery as CFDictionary) }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
