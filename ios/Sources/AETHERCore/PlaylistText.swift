// PlaylistText.swift — AETHERCore
// Android hands playlists out as M3U8 or CSV and reads M3U, M3U8 and CSV back in. This is the
// same across platforms, so it lives in the core: text in, entries out, and the reverse.
// Parsing never needs the network, and never throws: a line it cannot read is skipped.
// GPL-3.0 — AETHER.

import Foundation

public enum PlaylistText {
    /// The two shapes AETHER writes.
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        case m3u8 = "M3U8"
        case csv = "CSV"

        public var id: String { rawValue }

        public var fileExtension: String { self == .m3u8 ? "m3u8" : "csv" }
    }

    /// One song as a transfer file names it: words, not ids, because that is all such a file has.
    public struct Entry: Hashable, Sendable {
        public var title: String
        public var artist: String
        public var durationMs: Int64?
        public var videoID: String?

        public init(title: String, artist: String = "", durationMs: Int64? = nil, videoID: String? = nil) {
            self.title = title
            self.artist = artist
            self.durationMs = durationMs
            self.videoID = videoID
        }
    }

    // MARK: Writing

    public static func m3u8(name: String, entries: [Entry]) -> String {
        var lines = ["#EXTM3U", "#PLAYLIST:AETHER — \(name)"]
        for entry in entries {
            let seconds = (entry.durationMs ?? 0) / 1000
            let who = entry.artist.isEmpty ? entry.title : "\(entry.artist) - \(entry.title)"
            lines.append("#EXTINF:\(seconds),\(who)")
            if let id = entry.videoID, !id.isEmpty {
                lines.append("https://music.youtube.com/watch?v=\(id)")
            } else {
                lines.append(entry.title)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func csv(entries: [Entry]) -> String {
        var lines = ["Title,Artist,Duration (ms)"]
        for entry in entries {
            let ms = entry.durationMs.map(String.init) ?? ""
            lines.append([quoted(entry.title), quoted(entry.artist), ms].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func quoted(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Reading

    /// Whether this text is a playlist file in the M3U family.
    public static func isM3U(_ text: String) -> Bool {
        let head = text.prefix(4096)
        return head.contains("#EXTM3U") || head.contains("#EXTINF")
    }

    /// Everything a transfer file names, in order, without duplicates of the same title.
    public static func parse(_ text: String) -> [Entry] {
        let normalised = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let entries = isM3U(normalised) ? parseM3U(normalised) : parseRows(normalised)
        var seen = Set<String>()
        return entries.filter { entry in
            seen.insert((entry.title + "\u{1}" + entry.artist).lowercased()).inserted
        }
    }

    private static func parseM3U(_ text: String) -> [Entry] {
        var entries: [Entry] = []
        var pending: Entry?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXTINF") {
                // A file that leaves the location line out still names the song above it.
                if let previous = pending { entries.append(previous) }
                pending = extinf(line)
                continue
            }
            if line.hasPrefix("#") { continue }
            if var entry = pending {
                entry.videoID = videoID(in: line)
                entries.append(entry)
                pending = nil
            } else if !line.contains("://") {
                // A bare line is just a name.
                entries.append(Entry(title: line))
            }
        }
        if let leftover = pending { entries.append(leftover) }
        return entries
    }

    /// `#EXTINF:212,Artist - Title` — the length and the words between them.
    private static func extinf(_ line: String) -> Entry {
        var rest = line
        if let colon = rest.firstIndex(of: ":") { rest = String(rest[rest.index(after: colon)...]) }
        var seconds: Int64?
        var words = rest
        if let comma = rest.firstIndex(of: ",") {
            seconds = Int64(rest[rest.startIndex..<comma].trimmingCharacters(in: .whitespaces))
            words = String(rest[rest.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
        }
        let (artist, title) = splitPair(words)
        return Entry(title: title, artist: artist, durationMs: seconds.map { $0 * 1000 })
    }

    /// `Artist - Title`, or just a title when there is no dash to split on.
    private static func splitPair(_ words: String) -> (artist: String, title: String) {
        guard let dash = words.range(of: " - ", options: .backwards) else { return ("", words) }
        let artist = String(words[words.startIndex..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
        let title = String(words[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
        return (artist, title.isEmpty ? words : title)
    }

    private static func videoID(in line: String) -> String? {
        guard let range = line.range(of: "v=") else { return nil }
        let tail = line[range.upperBound...]
        let id = tail.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return id.count >= 6 ? String(id) : nil
    }

    /// CSV, or a plain list of one song a line.
    private static func parseRows(_ text: String) -> [Entry] {
        var entries: [Entry] = []
        var sawHeader = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let fields = fields(of: line)
            if !sawHeader, let first = fields.first?.lowercased(),
               first.contains("title") || first.contains("track") || first.contains("name") {
                sawHeader = true
                continue
            }
            sawHeader = true
            guard let title = fields.first?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
            let artist = fields.count > 1 ? fields[1].trimmingCharacters(in: .whitespaces) : ""
            let ms = fields.count > 2 ? Int64(fields[2].trimmingCharacters(in: .whitespaces)) : nil
            entries.append(Entry(title: title, artist: artist, durationMs: ms))
        }
        return entries
    }

    /// Splits a CSV line, honouring quotes and doubled quotes inside them.
    private static func fields(of line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "\"" {
                if quoted, line.index(after: index) < line.endIndex, line[line.index(after: index)] == "\"" {
                    current.append("\"")
                    index = line.index(index, offsetBy: 2)
                    continue
                }
                quoted.toggle()
            } else if character == ",", !quoted {
                fields.append(current)
                current = ""
            } else {
                current.append(character)
            }
            index = line.index(after: index)
        }
        fields.append(current)
        return fields
    }
}
