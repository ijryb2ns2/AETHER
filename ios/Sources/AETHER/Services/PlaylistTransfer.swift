// PlaylistTransfer.swift — AETHER (iOS)
// Android's transfer panes: take a collection out of AETHER as M3U8 or CSV, and bring one in
// from an M3U, M3U8 or CSV file. Reading is the core's job (PlaylistText); this finds the songs
// the file names in YouTube Music and hands them back as something to play or keep.
// GPL-3.0 — AETHER.

import Combine
import Foundation

@MainActor
final class PlaylistTransfer: ObservableObject {
    static let shared = PlaylistTransfer()

    /// A file waiting for the share sheet.
    struct ShareFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @Published private(set) var isBusy = false
    @Published private(set) var message: String?

    /// Writes a collection out and hands back the file, so the system share sheet can take it.
    func write(tracks: [Track], name: String, format: PlaylistText.Format) -> ShareFile? {
        let entries = tracks.map { track in
            PlaylistText.Entry(
                title: track.title,
                artist: track.artistLine,
                durationMs: track.durationMs,
                // Only a service recording has an id another player could follow.
                videoID: track.id.source == YTSource.source ? track.id.value : nil)
        }
        let text = format == .m3u8
            ? PlaylistText.m3u8(name: name, entries: entries)
            : PlaylistText.csv(entries: entries)
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent((cleaned.isEmpty ? "AETHER playlist" : cleaned) + "." + format.fileExtension)
        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            return ShareFile(url: file)
        } catch {
            message = "The file could not be written."
            return nil
        }
    }

    /// Reads a playlist file, finds what it names, and — when the account is connected — keeps
    /// the result as a playlist of its own. Returns the songs found, in the file's order.
    @discardableResult
    func importFile(_ url: URL, account: YouTubeMusicAccount, name: String?) async -> [YouTubePlaylistVideo] {
        isBusy = true
        defer { isBusy = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            message = "That file could not be read."
            return []
        }
        let entries = PlaylistText.parse(text)
        guard !entries.isEmpty else {
            message = "No songs were found in that file."
            return []
        }
        guard account.isConnected else {
            message = "Sign in to YouTube Music to bring songs in — AETHER has to find them there."
            return []
        }

        // A file can name any number of songs; this many is what one import will look up.
        let asked = Array(entries.prefix(200))
        let songs = await account.matchSongs(asked)
        guard !songs.isEmpty else {
            message = "None of the \(asked.count) songs could be found in YouTube Music."
            return []
        }

        let title = name?.isEmpty == false ? name! : url.deletingPathExtension().lastPathComponent
        let kept = await account.createPlaylist(title: title, songs: songs)
        let missing = asked.count - songs.count
        var summary = "Found \(songs.count) of \(asked.count)"
        if missing > 0 { summary += " · \(missing) not found" }
        summary += kept ? " · saved as “\(title)”" : ""
        message = summary
        return songs
    }

    /// What the last import said, once.
    func takeMessage() -> String? {
        defer { message = nil }
        return message
    }
}
