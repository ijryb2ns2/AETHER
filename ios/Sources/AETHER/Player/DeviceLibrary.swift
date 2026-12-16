// DeviceLibrary.swift — AETHER (iOS)
// What is on the phone: songs kept for offline (Android's Downloads/KeptFiles) and files
// imported from its own storage (OnThisPhone). One store answers "is this song already
// here?" — the player asks before it goes to the network, so a kept song plays on a train
// with no signal, and an imported file plays at all.
// GPL-3.0 — AETHER.

import AVFoundation
import Combine
import Foundation

@MainActor
final class DeviceLibrary: ObservableObject {
    static let shared = DeviceLibrary()

    /// One file on the phone: a kept YouTube Music song, or a file the listener imported.
    struct Song: Codable, Identifiable, Hashable {
        let id: String            // the core track id: "ytm:…" kept, "local:…" imported
        var title: String
        var artist: String
        var artworkURL: String?
        var durationMs: Int64?
        var fileName: String
        var addedAt: Date
        var isImport: Bool
    }

    enum KeepError: LocalizedError {
        case refused(Int?)
        case noFile

        var errorDescription: String? {
            switch self {
            case .refused(let status):
                return status.map { "The service refused the download (\($0))." }
                    ?? "The service refused the download."
            case .noFile:
                return "The download did not arrive."
            }
        }
    }

    @Published private(set) var songs: [Song] = []
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var message: String?

    private let resolver = YouTubeMusicStreamResolver()
    private let root: URL
    private let keptDirectory: URL
    private let localDirectory: URL
    private let indexURL: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        root = documents.appendingPathComponent("AETHER", isDirectory: true)
        keptDirectory = root.appendingPathComponent("Kept", isDirectory: true)
        localDirectory = root.appendingPathComponent("Local", isDirectory: true)
        indexURL = root.appendingPathComponent("index.json")
        for directory in [keptDirectory, localDirectory] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        load()
    }

    // MARK: What is here

    var kept: [Song] { songs.filter { !$0.isImport } }
    var imported: [Song] { songs.filter { $0.isImport } }

    func song(_ trackID: String) -> Song? { songs.first { $0.id == trackID } }

    /// The file that holds this song, when it is on the phone.
    func fileURL(for trackID: String) -> URL? {
        guard let song = song(trackID) else { return nil }
        let directory = song.isImport ? localDirectory : keptDirectory
        let url = directory.appendingPathComponent(song.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func track(for song: Song) -> Track {
        Track(id: MediaId(song.id), title: song.title,
              artists: song.artist.isEmpty ? [] : [ArtistRef(name: song.artist)],
              album: nil, durationMs: song.durationMs,
              artwork: song.artworkURL.flatMap { Artwork.single(url: $0) } ?? .none)
    }

    // MARK: Keeping a song (Android's Downloads)

    /// Fetches the song's stream once and keeps the file, so it plays without a network.
    func keep(_ track: Track) async {
        guard !downloading.contains(track.id.value), fileURL(for: track.id.value) == nil else { return }
        downloading.insert(track.id.value)
        message = nil
        defer { downloading.remove(track.id.value) }
        do {
            let stream = try await resolver.resolve(videoID: track.id.key)
            var request = URLRequest(url: stream.url)
            for (key, value) in stream.headers { request.setValue(value, forHTTPHeaderField: key) }
            let (temp, response) = try await URLSession.shared.download(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw KeepError.refused(http.statusCode)
            }
            let name = Self.fileName(for: track.id.value, extension: Self.fileExtension(stream.mimeType))
            let destination = keptDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temp, to: destination)
            let song = Song(id: track.id.value, title: track.title, artist: track.artistLine,
                            artworkURL: track.artwork.url(px: 800), durationMs: track.durationMs,
                            fileName: name, addedAt: Date(), isImport: false)
            store(song)
            message = "Kept “\(track.title)” on this phone."
        } catch {
            message = error.localizedDescription
        }
    }

    /// Takes a kept song off the phone (the account's own copy is untouched).
    func remove(_ song: Song) {
        let directory = song.isImport ? localDirectory : keptDirectory
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(song.fileName))
        if let artworkURL = song.artworkURL, artworkURL.hasPrefix("file://"),
           let artwork = URL(string: artworkURL) {
            try? FileManager.default.removeItem(at: artwork)
        }
        songs.removeAll { $0.id == song.id }
        save()
    }

    // MARK: Importing the listener's own files (Android's OnThisPhone)

    /// Copies each file into AETHER's own folder and reads what it says about itself.
    func importFiles(_ urls: [URL]) async {
        var added = 0
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
            let name = UUID().uuidString + "." + ext
            let destination = localDirectory.appendingPathComponent(name)
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                message = "Could not copy \(url.lastPathComponent): \(error.localizedDescription)"
                continue
            }
            let asset = AVURLAsset(url: destination)
            let duration = try? await asset.load(.duration)
            let metadata = (try? await asset.load(.commonMetadata)) ?? []
            let title = Self.text(metadata, .commonIdentifierTitle) ?? url.deletingPathExtension().lastPathComponent
            let artist = Self.text(metadata, .commonIdentifierArtist) ?? ""
            var artworkURL: String?
            if let data = Self.data(metadata, .commonIdentifierArtwork) {
                let artworkName = name + ".jpg"
                let artworkPath = localDirectory.appendingPathComponent(artworkName)
                if (try? data.write(to: artworkPath)) != nil {
                    artworkURL = artworkPath.absoluteString
                }
            }
            let seconds = duration.map { CMTimeGetSeconds($0) } ?? 0
            let song = Song(id: "local:" + name, title: title, artist: artist, artworkURL: artworkURL,
                            durationMs: seconds > 0 ? Int64(seconds * 1000) : nil,
                            fileName: name, addedAt: Date(), isImport: true)
            store(song)
            added += 1
        }
        if added > 0 {
            message = added == 1 ? "Imported one file." : "Imported \(added) files."
        }
    }

    /// What the listener was told last, then clear it (so a message shows once).
    func takeMessage() -> String? {
        defer { message = nil }
        return message
    }

    // MARK: Files and the index

    private func store(_ song: Song) {
        songs.removeAll { $0.id == song.id }
        songs.append(song)
        songs.sort { $0.addedAt > $1.addedAt }
        save()
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? decoder.decode([Song].self, from: data) else { return }
        songs = decoded.sorted { $0.addedAt > $1.addedAt }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(songs) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private static func fileName(for trackID: String, extension ext: String) -> String {
        let safe = trackID.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        return safe + "." + ext
    }

    private static func fileExtension(_ mimeType: String) -> String {
        if mimeType.contains("webm") { return "webm" }
        if mimeType.contains("mpeg") { return "mp3" }
        if mimeType.contains("opus") { return "opus" }
        return "m4a"
    }

    private static func text(_ items: [AVMetadataItem], _ identifier: AVMetadataIdentifier) -> String? {
        for item in items where item.identifier == identifier {
            if let value = item.value as? String, !value.isEmpty { return value }
        }
        return nil
    }

    private static func data(_ items: [AVMetadataItem], _ identifier: AVMetadataIdentifier) -> Data? {
        for item in items where item.identifier == identifier {
            if let value = item.value as? Data { return value }
        }
        return nil
    }
}
