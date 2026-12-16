// LyricsFormatter.swift — AETHERCore
// Lyrics in a shape the lyrics screen can follow (core/lyrics LyricsFormatter.kt): synced times
// repaired when they can't be followed, plain lyrics paced across the song and marked estimated.
// Pure and deterministic; the provider's own answer is never changed, only what's shown.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import Foundation

public enum LyricsFormatter {
    private static let labelPattern = try! NSRegularExpression(
        pattern: #"^(intro|outro|verse|chorus|pre-chorus|prechorus|post-chorus|hook|bridge|refrain|interlude|break|instrumental)\b"#)
    private static let creditLabel = try! NSRegularExpression(
        pattern: #"(?i)^(?:lyrics(?:\s+by)?|lyricist|written\s+by|writers?|composed\s+by|composers?|produced\s+by|producers?|arranged\s+by|arrangers?|作词|作曲|编曲|作詞|編曲|词|曲|制作人|监制)\s*[:：]\s*\S.*$"#)
    private static let headingDash = try! NSRegularExpression(pattern: #"\s+[-–—]\s+"#)
    private static let bracketedPart = try! NSRegularExpression(pattern: #"[(（\[].*?[)）\]]"#)

    private static let phraseEnds: Set<Character> = [",", ";", ".", "!", "?", ":"]
    private static let minSongMs: Int64 = 20_000
    private static let headLines = 3
    private static let headingByMs: Int64 = 1_000
    private static let nameMarks: Set<Character> = [".", "'", "’", "-", "$", "&"]
    private static let minLinesToJudge = 6
    private static let minSpanFraction = 0.15
    private static let overrunToleranceMs: Int64 = 5_000
    private static let defaultLineMs: Int64 = 3_000
    private static let wordMs: Int64 = 350
    private static let maxWordsPerLine = 14
    private static let minWordsPerPiece = 4
    private static let lettersPerUnit = 9.0
    private static let breathWeight = 1.6
    private static let introFraction = 0.07
    private static let introMinMs: Int64 = 4_000
    private static let introMaxMs: Int64 = 18_000
    private static let outroFraction = 0.06
    private static let outroMinMs: Int64 = 4_000
    private static let outroMaxMs: Int64 = 20_000

    public static func forPlayback(_ lyrics: Lyrics, durationMs: Int64?, title: String? = nil) -> Lyrics {
        let duration = durationMs.flatMap { $0 >= minSongMs ? $0 : nil }
        switch lyrics {
        case .instrumental:
            return lyrics
        case .plain(let lines):
            if let duration, let paced = pace(lines, duration: duration) { return paced }
            return lyrics
        case .synced(let lines, let estimated):
            return repair(lines, estimated: estimated, duration: duration, title: title)
        }
    }

    // MARK: Synced

    private static func repair(_ lines: [SyncedLine], estimated: Bool, duration: Int64?, title: String?) -> Lyrics {
        let sung = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        if sung.isEmpty { return .synced(lines, estimated: estimated) }
        if timesSayNothing(sung, duration: duration) {
            if let duration, let paced = pace(lines.map(\.text), duration: duration) { return paced }
            return .plain(sung.map(\.text))
        }
        // A section label sung at a time is a pause, not words: it becomes a gap, keeping the timing.
        var work = lines.map { line -> SyncedLine in
            if line.words.isEmpty && isLabel(line.text) {
                return SyncedLine(startMs: line.startMs, text: "", endMs: line.endMs, words: [], background: nil, opposite: line.opposite)
            }
            return line
        }
        work = withoutHead(work, title: title)
        var repaired = false
        if let duration, let last = work.map(\.startMs).max(), last > duration + overrunToleranceMs {
            // Timed for a longer version (or in the wrong unit): fitted into this one.
            let factor = Double(duration - outroMinMs) / Double(last)
            work = work.map { scaled($0, factor) }
            repaired = true
        }
        let spread = spreadSharedStarts(work, duration: duration)
        if spread != work { repaired = true }
        var split: [SyncedLine] = []
        for (i, line) in spread.enumerated() {
            let nextStart = spread.dropFirst(i + 1).first { $0.startMs > line.startMs }?.startMs
            split += splitLong(line, nextStartMs: nextStart)
        }
        return .synced(split, estimated: estimated || repaired)
    }

    /// Whether the stamps can't place the lines: too few distinct ones, or all in a sliver of the song.
    private static func timesSayNothing(_ sung: [SyncedLine], duration: Int64?) -> Bool {
        if sung.count < minLinesToJudge { return false }
        let distinct = Set(sung.map(\.startMs)).count
        if distinct * 3 <= sung.count { return true }
        let span = (sung.map(\.startMs).max() ?? 0) - (sung.map(\.startMs).min() ?? 0)
        if let duration { return Double(span) < Double(duration) * minSpanFraction }
        return false
    }

    /// Runs of lines on one stamp spread evenly (by length) up to the next stamp.
    private static func spreadSharedStarts(_ lines: [SyncedLine], duration: Int64?) -> [SyncedLine] {
        var out: [SyncedLine] = []
        var i = 0
        while i < lines.count {
            var j = i
            while j + 1 < lines.count && lines[j + 1].startMs == lines[i].startMs && lines[j + 1].words.isEmpty { j += 1 }
            if j == i || !lines[i].words.isEmpty {
                out.append(lines[i])
                i += 1
                continue
            }
            let start = lines[i].startMs
            let end: Int64
            if j + 1 < lines.count {
                end = lines[j + 1].startMs
            } else {
                let e = start + Int64(j - i + 1) * defaultLineMs
                end = duration.map { min(e, $0) } ?? e
            }
            let run = Array(lines[i...j])
            let weights = run.map { weightOf($0.text) }
            var t = Double(start)
            let step = Double(max(end - start, 0)) / weights.reduce(0, +)
            for (k, line) in run.enumerated() {
                out.append(SyncedLine(startMs: Int64(t.rounded()), text: line.text, endMs: nil, words: line.words,
                                      background: line.background, opposite: line.opposite))
                t += weights[k] * step
            }
            i = j + 1
        }
        return out
    }

    /// A line too long for one screen, split at its phrases; the pieces share the line's time.
    private static func splitLong(_ line: SyncedLine, nextStartMs: Int64?) -> [SyncedLine] {
        let words = WordTiming.words(line)
        if words.count <= maxWordsPerLine { return [line] }
        let pieces = phrases(words)
        if pieces.count < 2 { return [line] }
        let end = line.endMs ?? nextStartMs ?? (line.startMs + Int64(words.count) * wordMs)
        let timed = !WordTiming.isEstimated(line)
        var index = 0
        var t = Double(line.startMs)
        let step = Double(max(end - line.startMs, 0)) / Double(words.count)
        var out: [SyncedLine] = []
        for piece in pieces {
            let start: Int64 = timed && index < line.words.count ? line.words[index].startMs : Int64(t.rounded())
            let pieceWords: [LyricsWord] = timed ? Array(line.words[index..<min(index + piece.count, line.words.count)]) : []
            index += piece.count
            t += Double(piece.count) * step
            out.append(SyncedLine(startMs: start, text: piece.joined(separator: " "), words: pieceWords,
                                  opposite: line.opposite))
        }
        return out
    }

    /// Words grouped at punctuation into pieces of at most `maxWordsPerLine`, evenly otherwise.
    private static func phrases(_ words: [String]) -> [[String]] {
        var out: [[String]] = []
        var current: [String] = []
        for w in words {
            current.append(w)
            let breaks = (w.last.map { phraseEnds.contains($0) } ?? false) && current.count >= minWordsPerPiece
            if breaks || current.count == maxWordsPerLine {
                out.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            // A short tail joins the piece before it when that still fits.
            if current.count < minWordsPerPiece, !out.isEmpty, out[out.count - 1].count + current.count <= maxWordsPerLine {
                out[out.count - 1] += current
            } else {
                out.append(current)
            }
        }
        return out
    }

    // MARK: Plain

    /// Plain lines paced across a song of `duration`; nil when there's nothing to sing.
    private static func pace(_ raw: [String], duration: Int64) -> Lyrics? {
        var lines: [String] = []
        for rawLine in raw {
            let l = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if isLabel(l) { continue }
            if l.isEmpty && (lines.isEmpty || lines[lines.count - 1].isEmpty) { continue }
            lines.append(l)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        let pieces: [String] = lines.flatMap { l -> [String] in
            if l.isEmpty { return [""] }
            return phrases(l.split(separator: " ").map(String.init).filter { !$0.isEmpty }).map { $0.joined(separator: " ") }
        }
        if !pieces.contains(where: { !$0.isEmpty }) { return nil }
        let intro = min(max(Int64((Double(duration) * introFraction).rounded()), introMinMs), introMaxMs)
        let outro = min(max(Int64((Double(duration) * outroFraction).rounded()), outroMinMs), outroMaxMs)
        let singing = max(duration - intro - outro, duration / 2)
        let weights = pieces.map { $0.isEmpty ? breathWeight : weightOf($0) }
        let step = Double(singing) / weights.reduce(0, +)
        var t = Double(intro)
        var timed: [SyncedLine] = []
        for (i, text) in pieces.enumerated() {
            timed.append(SyncedLine(startMs: Int64(t.rounded()), text: text))
            t += weights[i] * step
        }
        return .synced(timed, estimated: true)
    }

    /// How long a line takes, relatively: a moment to start, then by its letters.
    private static func weightOf(_ text: String) -> Double {
        1.0 + Double(text.filter { $0.isLetter || $0.isNumber }.count) / lettersPerUnit
    }

    /// The writers' names and the song's own name, set at the head of some files as if sung: gaps, keeping the timing.
    private static func withoutHead(_ lines: [SyncedLine], title: String?) -> [SyncedLine] {
        var out = lines
        var looked = 0
        var cleared = 0
        for i in out.indices {
            let line = out[i]
            if line.text.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if looked >= headLines { break }
            looked += 1
            if !isCredit(line.text) && !(title != nil && line.startMs < headingByMs && isHeading(line.text, title: title ?? "")) { break }
            out[i] = SyncedLine(startMs: line.startMs, text: "", endMs: line.endMs, words: [], background: nil, opposite: line.opposite)
            cleared += 1
        }
        if cleared == 0 { return lines }
        return out.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.count >= 2 ? out : lines
    }

    /// Who wrote it, as a file credits it at its head.
    public static func isCredit(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return false }
        if creditLabel.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil { return true }
        let names = t.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if names.count < 2 || names.contains(where: \.isEmpty) { return false }
        let words = names.map { $0.split(separator: " ").filter { !$0.isEmpty }.map(String.init) }
        if words.contains(where: { $0.count < 1 || $0.count > 4 }) { return false }
        return words.contains(where: { $0.count >= 2 }) && words.allSatisfy { name in name.allSatisfy(isNameWord) }
    }

    private static func isNameWord(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter, !first.isLowercase else { return false }
        return word.allSatisfy { $0.isLetter || nameMarks.contains($0) }
    }

    /// "Tum Hi Ho - Arijit Singh (…)": the song's own name and artist, set before its words.
    public static func isHeading(_ text: String, title: String) -> Bool {
        let parts = regexSplit(text, headingDash).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count < 2 || parts.contains(where: \.isEmpty) { return false }
        let wanted = key(title)
        let bare = key(title.replacingOccurrences(of: #"[(（\[].*?[)）\]]"#, with: " ", options: .regularExpression))
        if wanted.isEmpty { return false }
        return parts.contains { part in
            if key(part) == wanted { return true }
            let partBare = key(part.replacingOccurrences(of: #"[(（\[].*?[)）\]]"#, with: " ", options: .regularExpression))
            return !bare.isEmpty && partBare == bare
        }
    }

    private static func regexSplit(_ text: String, _ regex: NSRegularExpression) -> [String] {
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        var start = 0
        for m in matches {
            parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: start))
        return parts
    }

    private static func key(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// "[Chorus]", "(Verse 2)", "Chorus:", "[Bridge: Name]" — labels, not lyrics.
    public static func isLabel(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return false }
        if t.hasPrefix("[") && t.hasSuffix("]") { return true }
        var trimmed = t
        while trimmed.hasSuffix(":") { trimmed.removeLast() }
        trimmed = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "()")).trimmingCharacters(in: .whitespaces)
        let words = trimmed.lowercased()
        let looksLabel = t.hasSuffix(":") || (t.hasPrefix("(") && t.hasSuffix(")"))
        return looksLabel
            && labelPattern.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) != nil
            && words.split(separator: " ").count <= 4
    }

    private static func scaled(_ line: SyncedLine, _ factor: Double) -> SyncedLine {
        SyncedLine(startMs: Int64((Double(line.startMs) * factor).rounded()), text: line.text,
                   endMs: line.endMs.map { Int64((Double($0) * factor).rounded()) },
                   words: line.words.map { w in
                       LyricsWord(startMs: Int64((Double(w.startMs) * factor).rounded()),
                                  text: w.text,
                                  endMs: w.endMs.map { Int64((Double($0) * factor).rounded()) },
                                  syllables: w.syllables.map { s in
                                      LyricsSyllable(startMs: Int64((Double(s.startMs) * factor).rounded()),
                                                     endMs: Int64((Double(s.endMs) * factor).rounded()),
                                                     startChar: s.startChar, endChar: s.endChar)
                                  })
                   },
                   background: line.background.map { scaled($0, factor) },
                   opposite: line.opposite)
    }
}
