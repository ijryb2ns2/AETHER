// LrcLyrics.swift — provider-independent LRC timing parser.
// GPL-3.0 — AETHER; port of core/lyrics LRC rules.

import Foundation

public struct TimedLyricLine: Identifiable, Hashable, Codable, Sendable {
    public var id: Int { Int(startMs) }
    public let startMs: Int64
    public let endMs: Int64?
    public let text: String

    public init(startMs: Int64, endMs: Int64?, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public enum LrcLyricsParser {
    /// Reads standard LRC lines, enhanced timestamps, and multiple timestamps on one line.
    /// A malformed line is ignored; duplicate times are retained in source order.
    public static func parse(_ source: String) -> [TimedLyricLine] {
        let pattern = #"\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var entries: [(Int64, Int, String)] = []
        for (lineIndex, rawLine) in source.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            let lyric = regex.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lyric.isEmpty else { continue }
            for match in matches {
                guard let minuteRange = Range(match.range(at: 1), in: line),
                      let secondRange = Range(match.range(at: 2), in: line),
                      let minutes = Int(line[minuteRange]), let seconds = Int(line[secondRange]), seconds < 60 else { continue }
                var fraction = 0
                if let range = Range(match.range(at: 3), in: line) {
                    let raw = String(line[range])
                    fraction = Int(String((raw + String(repeating: "0", count: 3)).prefix(3))) ?? 0
                }
                entries.append((Int64(minutes * 60_000 + seconds * 1_000 + fraction), lineIndex, lyric))
            }
        }
        entries.sort { lhs, rhs in lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0 }
        return entries.enumerated().map { index, entry in
            let next = entries.indices.contains(index + 1) ? entries[index + 1].0 : nil
            return TimedLyricLine(startMs: entry.0, endMs: next, text: entry.2)
        }
    }
}
