// YouTubeMusicStreamResolver.swift — direct, open YouTube Music audio stream lookup.
// Uses the VISIONOS player identity measured in AETHER's Android resolver; no cookies, DRM, or
// signature deciphering. Unsupported/cipher-only responses fail rather than opening a web page.
// GPL-3.0 — AETHER.

import Foundation

struct YouTubeAudioStream: Sendable {
    let url: URL
    let mimeType: String
    let bitrate: Int
    let userAgent: String
}

final class YouTubeMusicStreamResolver {
    private struct PlayerIdentity {
        static let name = "VISIONOS"
        static let version = "1.02"
        static let id = "101"
        static let userAgent = "com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)"
        static let device: [String: Any] = [
            "deviceMake": "Apple", "deviceModel": "RealityDevice14,1",
            "osName": "visionOS", "osVersion": "25.6.0.23O471"
        ]
    }

    private let session: URLSession
    private let base = URL(string: "https://www.youtube.com/youtubei/v1")!

    init(session: URLSession = .shared) { self.session = session }

    func resolve(videoID: String) async throws -> YouTubeAudioStream {
        guard !videoID.isEmpty, videoID.range(of: #"^[A-Za-z0-9_-]{6,20}$"#, options: .regularExpression) != nil else {
            throw StreamError.invalidVideoID
        }
        let visitor = try await visitorData()
        var client: [String: Any] = [
            "clientName": PlayerIdentity.name,
            "clientVersion": PlayerIdentity.version,
            "hl": Locale.current.language.languageCode?.identifier ?? "en",
            "gl": Locale.current.region?.identifier ?? "US"
        ]
        PlayerIdentity.device.forEach { client[$0.key] = $0.value }
        if let visitor { client["visitorData"] = visitor }
        let payload: [String: Any] = [
            "context": ["client": client, "user": ["lockedSafetyMode": false]],
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true,
            "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]
        ]
        let json = try await post("player", payload: payload, visitor: visitor)
        let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String
        guard status == "OK" else {
            let reason = ((json["playabilityStatus"] as? [String: Any])?["reason"] as? String) ?? status ?? "unknown"
            throw StreamError.unavailable(reason)
        }
        if let returnedID = (json["videoDetails"] as? [String: Any])?["videoId"] as? String, returnedID != videoID {
            throw StreamError.unavailable("The service returned a different recording.")
        }
        let formats = ((json["streamingData"] as? [String: Any])?["adaptiveFormats"] as? [[String: Any]] ?? [])
            .filter { format in
                guard let mime = format["mimeType"] as? String,
                      let rawURL = format["url"] as? String,
                      let url = URL(string: rawURL),
                      url.scheme == "https", let host = url.host?.lowercased(),
                      host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") else { return false }
                return mime.lowercased().hasPrefix("audio/mp4")
                    && format["isDrc"] as? Bool != true
            }
            .sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
        guard let format = formats.first,
              let rawURL = format["url"] as? String,
              let url = URL(string: rawURL),
              let mime = format["mimeType"] as? String else {
            throw StreamError.noPlayableFormat
        }
        return YouTubeAudioStream(url: url, mimeType: mime, bitrate: format["bitrate"] as? Int ?? 0,
                                  userAgent: PlayerIdentity.userAgent)
    }

    private func visitorData() async throws -> String? {
        var components = URLComponents(url: base.appendingPathComponent("visitor_id"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]
        let client: [String: Any] = [
            "clientName": PlayerIdentity.name, "clientVersion": PlayerIdentity.version,
            "deviceMake": "Apple", "deviceModel": "RealityDevice14,1",
            "osName": "visionOS", "osVersion": "25.6.0.23O471",
            "hl": "en", "gl": Locale.current.region?.identifier ?? "US"
        ]
        let json = try await postURL(components.url!, payload: ["context": ["client": client]])
        return (json["responseContext"] as? [String: Any])?["visitorData"] as? String
    }

    private func post(_ endpoint: String, payload: [String: Any], visitor: String?) async throws -> [String: Any] {
        var components = URLComponents(url: base.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]
        return try await postURL(components.url!, payload: payload, visitor: visitor)
    }

    private func postURL(_ url: URL, payload: [String: Any], visitor: String? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(PlayerIdentity.id, forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(PlayerIdentity.version, forHTTPHeaderField: "X-Youtube-Client-Version")
        request.setValue(PlayerIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        if let visitor { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw StreamError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw StreamError.http(http.statusCode) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw StreamError.badResponse }
        return json
    }

    enum StreamError: LocalizedError {
        case invalidVideoID, badResponse, noPlayableFormat, unavailable(String), http(Int)
        var errorDescription: String? {
            switch self {
            case .invalidVideoID: return "This YouTube Music item has no valid video ID."
            case .badResponse: return "YouTube Music returned an unreadable audio response."
            case .noPlayableFormat: return "No directly playable AAC audio stream was returned."
            case .unavailable(let reason): return "This track cannot be played here: \(reason)"
            case .http(let code): return "Audio stream request failed (HTTP \(code))."
            }
        }
    }
}
