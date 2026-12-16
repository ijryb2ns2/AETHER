// LyricsParsing.swift — AETHERCore
// Reads lyrics as providers write them: LRC (core/lyrics LrcParser.kt), Apple's TTML (Ttml.kt),
// LRCLIB's `lyricsfile` (WordTiming.kt's LyricsFile), and the envelopes some libraries wrap their
// answers in (ProviderText.kt). Untrusted input: nothing here throws, and what can't be read is
// nil or empty.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

extension NSRegularExpression {
    /// Every match in `text`, as the ranges callers walk: the same list `matches(in:range:)` gives.
    func findAll(in text: String, range: NSRange) -> [NSTextCheckingResult] {
        matches(in: text, options: [], range: range)
    }
}

// MARK: - LRC

public enum LrcParser {
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2})(?::(\d{1,2}))?(?:[.:](\d{1,3}))?]"#)
    private static let leadingStamps = try! NSRegularExpression(
        pattern: #"^\s*((?:\[\d{1,3}:\d{1,2}(?::\d{1,2})?(?:[.:]\d{1,3})?]\s*)+)(.*)$"#)
    private static let offsetTag = try! NSRegularExpression(pattern: #"^\s*\[offset:\s*([+-]?\d+)\s*]\s*$"#,
                                                            options: [.caseInsensitive])
    private static let wordStamp = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>"#)
    private static let spaces = try! NSRegularExpression(pattern: #"\s+"#)

    private static func group(_ text: String, _ match: NSTextCheckingResult, _ index: Int) -> String {
        guard match.numberOfRanges > index, let range = Range(match.range(at: index), in: text) else { return "" }
        return String(text[range])
    }

    public static func parse(_ text: String?) -> [SyncedLine] {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var offsetMs: Int64 = 0
        var lines: [SyncedLine] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let ns = raw as NSString
            if let m = offsetTag.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) {
                offsetMs = Int64(group(raw, m, 1)) ?? 0
                continue
            }
            let full = NSRange(location: 0, length: ns.length)
            guard let m = leadingStamps.firstMatch(in: raw, range: full) else { continue }
            let stamps = group(raw, m, 1)
            let body = group(raw, m, 2)
            let (clean, timed) = words(body)
            let stampNS = stamps as NSString
            var starts: [Int64] = []
            for sm in stamp.findAll(in: stamps, range: NSRange(location: 0, length: stampNS.length)) {
                if let value = millis(stamps, sm) { starts.append(value) }
            }
            guard let first = starts.min() else { continue }
            for start in starts {
                // A repeated line (several stamps) repeats its words' timing from each start.
                let shift = start - first
                lines.append(SyncedLine(startMs: start, text: clean,
                                        words: timed.map { LyricsWord(startMs: $0.startMs + shift, text: $0.text) }))
            }
        }
        // In LRC a positive offset makes lyrics appear sooner.
        let shifted = lines.map { line in
            SyncedLine(startMs: max(line.startMs - offsetMs, 0), text: line.text,
                       words: line.words.map { LyricsWord(startMs: max($0.startMs - offsetMs, 0), text: $0.text) })
        }.sorted { $0.startMs < $1.startMs }
        return collapseLeadingGaps(shifted)
    }

    private static func words(_ body: String) -> (String, [LyricsWord]) {
        let ns = body as NSString
        let stamps = wordStamp.findAll(in: body, range: NSRange(location: 0, length: ns.length))
        if stamps.isEmpty { return (collapseAndTrim(body), []) }
        var text = ""
        var timeAt: [Int64?] = []
        var current: Int64?
        var cursor = 0
        for stamp in stamps {
            let range = stamp.range
            let fragment = ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            appendFragment(fragment, current, &text, &timeAt)
            if let t = wordMillis(body, stamp) { current = t }
            cursor = range.location + range.length
        }
        appendFragment(ns.substring(from: cursor), current, &text, &timeAt)
        var all: [LyricsWord] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            if chars[i].isWhitespace { i += 1; continue }
            let start = i
            while i < chars.count && !chars[i].isWhitespace { i += 1 }
            guard let time = timeAt[start] else { continue }
            all.append(LyricsWord(startMs: time, text: String(chars[start..<i])))
        }
        let trimmed = collapseAndTrim(text)
        let expected = trimmed.split(separator: " ").filter { !$0.isEmpty }.count
        return (trimmed, all.count == expected ? all : [])
    }

    private static func collapseAndTrim(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func appendFragment(_ fragment: String, _ time: Int64?, _ text: inout String, _ timeAt: inout [Int64?]) {
        for c in fragment {
            text.append(c)
            timeAt.append(time)
        }
    }

    private static func wordMillis(_ body: String, _ match: NSTextCheckingResult) -> Int64? {
        let mm = group(body, match, 1), ss = group(body, match, 2), ff = group(body, match, 3)
        guard let minutes = Int64(mm), let seconds = Int64(ss), seconds < 60 else { return nil }
        let fractionMs: Int64
        switch ff.count {
        case 0: fractionMs = 0
        case 1: fractionMs = (Int64(ff) ?? 0) * 100
        case 2: fractionMs = (Int64(ff) ?? 0) * 10
        default: fractionMs = Int64(ff) ?? 0
        }
        return (minutes * 60 + seconds) * 1000 + fractionMs
    }

    private static func millis(_ body: String, _ match: NSTextCheckingResult) -> Int64? {
        let a = group(body, match, 1), b = group(body, match, 2)
        let third = group(body, match, 3), dotted = group(body, match, 4)
        // "[mm:ss:xx]" (an old way of writing hundredths) is far more common than an hour field:
        // a third colon group is hours only when a fraction follows it ("[h:mm:ss.xx]").
        let c = dotted.isEmpty ? "" : third
        let fraction = dotted.isEmpty ? third : dotted
        guard let first = Int64(a), let second = Int64(b) else { return nil }
        let minutes: Int64, seconds: Int64
        if !c.isEmpty {
            guard let thirdValue = Int64(c) else { return nil }
            if second >= 60 || thirdValue >= 60 { return nil }
            minutes = first * 60 + second
            seconds = thirdValue
        } else {
            if second >= 60 { return nil }
            minutes = first
            seconds = second
        }
        let fractionMs: Int64
        switch fraction.count {
        case 0: fractionMs = 0
        case 1: fractionMs = (Int64(fraction) ?? 0) * 100
        case 2: fractionMs = (Int64(fraction) ?? 0) * 10
        default: fractionMs = Int64(fraction) ?? 0
        }
        return (minutes * 60 + seconds) * 1000 + fractionMs
    }

    /// Several empty lines in a row say no more than one.
    private static func collapseLeadingGaps(_ lines: [SyncedLine]) -> [SyncedLine] {
        var out: [SyncedLine] = []
        for line in lines {
            if line.text.isEmpty && out.last?.text.isEmpty == true { continue }
            out.append(line)
        }
        return out
    }

    /// Synced lyrics from LRC, or nil when nothing in it has words.
    public static func synced(_ text: String?) -> Lyrics? {
        let lines = parse(text)
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        return .synced(lines, estimated: false)
    }

    /// Plain lyrics: the lines as written, without blank runs at the ends.
    public static func plain(_ text: String?) -> Lyrics? {
        guard let text else { return nil }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        guard lines.contains(where: { !$0.isEmpty }) else { return nil }
        return .plain(lines)
    }

    /// Lines with the empty gaps that LRC marks with bare stamps, given a min gap.
    public static func withGaps(_ lines: [SyncedLine]) -> [SyncedLine] {
        guard !lines.isEmpty else { return lines }
        var out: [SyncedLine] = []
        if lines[0].startMs >= minGapMs { out.append(SyncedLine(startMs: 0, text: "")) }
        for (i, line) in lines.enumerated() {
            out.append(line)
            guard i + 1 < lines.count else { break }
            guard let sungUntil = line.sungUntilMs else { continue }
            let gross = max(sungUntil, line.background?.sungUntilMs ?? 0)
            let next = lines[i + 1]
            if next.startMs - gross >= minGapMs && gross > line.startMs {
                out.append(SyncedLine(startMs: gross, text: ""))
            }
        }
        return out
    }
    /// Shorter breaks aren't worth a pause in the words.
    public static let minGapMs: Int64 = 4_000
}

// MARK: - LRCLIB lyricsfile

/// LRCLIB's `lyricsfile`: a small YAML document with, per line, its text, `start_ms`, `end_ms`,
/// and — for word-synced lyrics — its words. A tolerant reader of just that shape, failing to an
/// empty list.
public enum LyricsFile {
    private struct Item {
        var text: String?
        var start: Int64?
        var end: Int64?
        var words: [Item] = []
    }
    public static func parse(_ text: String?) -> [SyncedLine] {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var items: [Item] = []
        var inLines = false
        var lineIndent = -1
        var wordsKeyIndent = -1
        var currentIndex: Int?
        var wordIndentMode = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let indent = raw.count - raw.drop(while: { $0 == " " }).count
            let body = raw.trimmingCharacters(in: .whitespaces)
            if !inLines {
                if body == "lines:" { inLines = true }
                continue
            }
            if indent == 0 && !body.hasPrefix("-") { break }
            let dash = body.hasPrefix("-")
            let entry = dash ? String(body.dropFirst()).trimmingCharacters(in: .whitespaces) : body
            var targetIsWord = false
            var newLineItem = false
            if dash && (lineIndent < 0 || indent <= lineIndent) {
                lineIndent = indent
                items.append(Item())
                currentIndex = items.count - 1
                wordIndentMode = false
                wordsKeyIndent = -1
                newLineItem = true
            } else if dash && wordsKeyIndent >= 0 && indent >= wordsKeyIndent {
                if let ci = currentIndex {
                    items[ci].words.append(Item())
                }
                targetIsWord = true
            } else if dash {
                continue
            } else if wordsKeyIndent >= 0 && indent > wordsKeyIndent && targetIsWordIndex(items, currentIndex) {
                targetIsWord = true
            } else {
                if wordsKeyIndent >= 0 && indent <= wordsKeyIndent {
                    wordsKeyIndent = -1
                    wordIndentMode = false
                }
                targetIsWord = false
            }
            let key = entry.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            let value = entry.contains(":") ? entry.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)[1].trimmingCharacters(in: .whitespaces) : ""
            func assign(_ item: inout Item) {
                switch key {
                case "text": item.text = unquote(value)
                case "start_ms": item.start = Int64(value)
                case "end_ms": item.end = Int64(value)
                default: break
                }
            }
            if targetIsWord {
                if let ci = currentIndex, !items[ci].words.isEmpty {
                    assign(&items[ci].words[items[ci].words.count - 1])
                }
            } else if let ci = currentIndex {
                if key == "words" && !targetIsWord {
                    wordsKeyIndent = indent
                    wordIndentMode = false
                } else {
                    assign(&items[ci])
                }
            }
            _ = newLineItem
        }
        return items.compactMap { item -> SyncedLine? in
            guard let start = item.start else { return nil }
            let words = item.words.compactMap { w -> LyricsWord? in
                guard let s = w.start else { return nil }
                let t = (w.text ?? "").trimmingCharacters(in: .whitespaces)
                return t.isEmpty ? nil : LyricsWord(startMs: s, text: t)
            }
            return SyncedLine(startMs: start, text: item.text ?? "",
                              endMs: item.end.flatMap { $0 > start ? $0 : nil }, words: words)
        }.sorted { $0.startMs < $1.startMs }
    }

    private static func targetIsWordIndex(_ items: [Item], _ currentIndex: Int?) -> Bool {
        guard let ci = currentIndex else { return false }
        return !items[ci].words.isEmpty
    }

    /// Adds what `file` knows to `lrc`: each LRC line takes the end time (and words) of the file's
    /// line starting at the same moment (within 50 ms) with the same text. Nothing else changes.
    public static func enrich(_ lrc: [SyncedLine], _ file: [SyncedLine]) -> [SyncedLine] {
        if file.isEmpty { return lrc }
        return lrc.map { line in
            guard let match = file.first(where: { abs($0.startMs - line.startMs) <= 50 && $0.text.trimmingCharacters(in: .whitespaces) == line.text.trimmingCharacters(in: .whitespaces) }) else {
                return line
            }
            let words = (line.words.isEmpty && match.words.count == WordTiming.words(line).count) ? match.words : line.words
            return SyncedLine(startMs: line.startMs, text: line.text, endMs: line.endMs ?? match.endMs,
                              words: words, background: line.background, opposite: line.opposite)
        }
    }

    private static func unquote(_ value: String) -> String {
        let chars = Array(value)
        if chars.count >= 2 && chars.first == "'" && chars.last == "'" {
            return String(chars.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if chars.count >= 2 && chars.first == "\"" && chars.last == "\"" {
            return String(chars.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        return value
    }
}

// MARK: - Word timing

public enum WordTiming {
    /// Singing rarely spends longer on a syllable; beyond this the line just waits fully shown.
    public static let maxMsPerSyllable: Double = 380
    public static let shareOfGap: Double = 0.85
    public static let lastLineMsPerSyllable: Double = 300

    /// The words of `line` as the screen shows them (split on spaces).
    public static func words(_ line: SyncedLine) -> [String] {
        line.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }
    /// Whether `line`'s word times are estimated rather than the provider's.
    public static func isEstimated(_ line: SyncedLine) -> Bool {
        line.words.count != words(line).count
    }
    /// When each word of `line` appears; `nextStartMs` is the next line's start, if any.
    public static func starts(_ line: SyncedLine, nextStartMs: Int64?) -> [Int64] {
        let words = words(line)
        if words.isEmpty { return [] }
        if !isEstimated(line) {
            var last = line.startMs
            return line.words.map { w in
                let v = max(last, w.startMs)
                last = v
                return v
            }
        }
        let weights = weights(words)
        let total = weights.reduce(0, +)
        let span = self.span(line, nextStartMs: nextStartMs, total: total)
        var before = 0.0
        return weights.map { w in
            let v = Int64(Double(line.startMs) + span * (before / total))
            before += w
            return v
        }
    }
    public static func end(_ line: SyncedLine, nextStartMs: Int64?) -> Int64 {
        let words = words(line)
        let starts = starts(line, nextStartMs: nextStartMs)
        guard let last = starts.last else { return line.startMs }
        let endValue: Int64
        if !isEstimated(line) {
            let lastWord = Int64(syllables(words.last ?? "") * lastLineMsPerSyllable)
            endValue = line.endMs.flatMap { $0 > last ? $0 : nil } ?? (last + lastWord)
        } else {
            let total = weights(words).reduce(0, +)
            endValue = Int64(Double(line.startMs) + span(line, nextStartMs: nextStartMs, total: total))
        }
        if let nextStartMs, nextStartMs > last {
            return max(last, min(endValue, nextStartMs))
        }
        return max(last, endValue)
    }

    private static func weights(_ words: [String]) -> [Double] {
        words.enumerated().map { i, word in
            let pause: Double = (i > 0 && pauseAfter.contains(words[i - 1].last ?? " ")) ? 0.5 : 0.0
            return syllables(word) + pause
        }
    }
    private static let pauseAfter: Set<Character> = [",", ";", ":", ".", "!", "?", "—", "–"]

    public static func syllables(_ word: String) -> Double {
        let lower = word.lowercased().filter { $0.isLetter }
        if lower.isEmpty { return 1 }
        var groups = 0
        var previousVowel = false
        for c in lower {
            let isVowel = vowels.contains(c)
            if isVowel && !previousVowel { groups += 1 }
            previousVowel = isVowel
        }
        if groups > 1 && lower.hasSuffix("e") && !lower.hasSuffix("le") && lower.count > 3 { groups -= 1 }
        return Double(max(groups, 1))
    }
    private static let vowels: Set<Character> = Set("aeiouyàáâãäåæèéêëìíîïòóôõöøùúûüýÿœ")

    private static func span(_ line: SyncedLine, nextStartMs: Int64?, total: Double) -> Double {
        let window: Double
        if let end = line.endMs, end > line.startMs {
            window = Double(end - line.startMs)
        } else if let nextStartMs, nextStartMs > line.startMs {
            window = Double(Int64(Double(nextStartMs - line.startMs) * shareOfGap))
        } else {
            window = total * lastLineMsPerSyllable
        }
        return min(window, total * maxMsPerSyllable)
    }
}

// MARK: - TTML

public enum Ttml {
    private static let skippedRoles: Set<String> = ["x-translation", "x-roman"]
    private static let backgroundRole = "x-bg"

    public static func parse(_ ttml: String) -> [SyncedLine] {
        guard let root = XMLTree.parse(ttml) else { return [] }
        let paragraphs = root.descendants(named: "p")
        var sung: [(SyncedLine, String?)] = []
        for p in paragraphs {
            guard let line = lineFrom(p) else { continue }
            let agent = p.attr("ttm:agent")
            sung.append((line, agent.isEmpty ? nil : agent))
        }
        sung.sort { $0.0.startMs < $1.0.startMs }
        let types = agentTypes(root)
        let sides = Voices.sides(sung.map { $0.1 }, types)
        let marked = sung.enumerated().map { i, item in item.0.with(opposite: sides[i]) }
        return LrcParser.withGaps(marked)
    }

    private static func agentTypes(_ root: XMLTree.Node) -> [String: String] {
        var agents = root.descendants(named: "ttm:agent")
        if agents.isEmpty { agents = root.descendants(named: "agent") }
        var types: [String: String] = [:]
        for agent in agents {
            let id = agent.attr("xml:id")
            let type = agent.attr("type")
            if !id.isEmpty && !type.isEmpty { types[id] = type }
        }
        return types
    }

    private static func lineFrom(_ p: XMLTree.Node) -> SyncedLine? {
        var pieces: [Run] = []
        var backing: [Run] = []
        collect(p, &pieces, &backing)
        let words = Runs.words(pieces, spacingIsExplicit: true)
        let background: SyncedLine? = {
            let b = Runs.words(backing, spacingIsExplicit: true)
            guard let first = b.first, let last = b.last else { return nil }
            return SyncedLine(startMs: first.startMs, text: b.map(\.text).joined(separator: " "),
                              endMs: last.endMs, words: b)
        }()
        if words.isEmpty {
            let raw = p.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            guard !text.isEmpty, let begin = time(p.attr("begin")) else { return nil }
            let end = time(p.attr("end")).flatMap { $0 > begin ? $0 : nil }
            return SyncedLine(startMs: begin, text: text, endMs: end)
        }
        let begin = time(p.attr("begin")) ?? words[0].startMs
        return SyncedLine(startMs: min(begin, words[0].startMs),
                          text: words.map(\.text).joined(separator: " "),
                          endMs: words.last?.endMs, words: words, background: background)
    }

    private static func collect(_ node: XMLTree.Node, _ out: inout [Run], _ backing: inout [Run]) {
        for child in node.children {
            switch child {
            case .text(let text):
                if !text.isEmpty { out.append(Run(startMs: -1, endMs: -1, raw: text)) }
            case .element(let element):
                let role = element.attr("ttm:role")
                if skippedRoles.contains(role) { continue }
                let isBacking = role == backgroundRole
                let begin = time(element.attr("begin"))
                let end = time(element.attr("end"))
                if let begin, let end, !hasTimedChild(element) {
                    let run = Run(startMs: begin, endMs: end, raw: element.textContent)
                    if isBacking { backing.append(run) } else { out.append(run) }
                } else if isBacking {
                    // A backing element inside a backing element: nothing it holds is the lead's.
                    var ignored: [Run] = []
                    collect(element, &ignored, &backing)
                } else {
                    collect(element, &out, &backing)
                }
            }
        }
    }

    private static func hasTimedChild(_ node: XMLTree.Node) -> Bool {
        for child in node.children {
            if case .element(let e) = child {
                if !e.attr("begin").isEmpty || hasTimedChild(e) { return true }
            }
        }
        return false
    }

    /// TTML clock values: `27.395`, `1:05.20`, `1:02:03.4`, `12.5s`, `250ms`; in milliseconds.
    public static func time(_ value: String?) -> Int64? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasSuffix("ms") {
            return Double(raw.dropLast(2)).map { Int64($0) }
        }
        let parts = (raw.hasSuffix("s") ? String(raw.dropLast()) : raw).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let seconds: Double?
        switch parts.count {
        case 1: seconds = Double(parts[0])
        case 2: seconds = Double(parts[0]).flatMap { m in Double(parts[1]).map { m * 60 + $0 } }
        case 3: seconds = Double(parts[0]).flatMap { h in Double(parts[1]).flatMap { m in Double(parts[2]).map { h * 3600 + m * 60 + $0 } } }
        default: seconds = nil
        }
        guard let seconds else { return nil }
        return Int64((seconds * 1000).rounded(.towardZero))
    }
}

/// One run of text as a provider wrote it, its spacing untouched; a start below zero is text with no time of its own.
struct Run {
    let startMs: Int64
    let endMs: Int64
    let raw: String
    var timed: Bool { startMs >= 0 }
}

enum Runs {
    /// Runs glued into words, each keeping its runs as syllables. Every format that times syllables
    /// says which belong together by leaving the space out: Apple's `<span>e</span><span>nough</span>`,
    /// QQ's `e(31839,157)nough(31996,533)`.
    static func words(_ runs: [Run], spacingIsExplicit: Bool = false) -> [LyricsWord] {
        let glue = spacingIsExplicit || runs.contains { $0.raw.contains(where: \.isWhitespace) }
            || runs.contains { r in r.raw.contains(where: Scripts.unspaced) }
        var words: [LyricsWord] = []
        var current = ""
        var prefix = ""
        var parts: [LyricsSyllable] = []
        var start: Int64 = 0
        var end: Int64 = 0
        var timed = false
        func flush() {
            let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty && timed {
                words.append(LyricsWord(startMs: start, text: text, endMs: max(start, end),
                                        syllables: normalized(parts, text.count)))
            }
            current = ""
            parts = []
            timed = false
        }
        for run in runs {
            if !run.timed {
                let raw = run.raw
                if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { flush(); continue }
                let leads = raw.first?.isWhitespace == true
                let trails = raw.last?.isWhitespace == true
                if leads { flush() }
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !leads && timed {
                    current += trimmed
                } else if !trails {
                    prefix += trimmed
                }
                if trails { flush() }
                continue
            }
            let content = run.raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty { flush(); continue }
            let joins = glue && !current.isEmpty && !(run.raw.first?.isWhitespace ?? false)
            if !joins { flush() }
            if current.isEmpty {
                start = run.startMs
                end = run.startMs
                current += prefix
                prefix = ""
            }
            let from = current.count
            current += content
            let runEnd = max(run.startMs, run.endMs)
            parts.append(LyricsSyllable(startMs: run.startMs, endMs: runEnd, startChar: from, endChar: current.count))
            end = max(end, runEnd)
            timed = true
            if !glue || (run.raw.last?.isWhitespace ?? false) { flush() }
        }
        flush()
        return words
    }

    /// A word's syllables made to cover it end to end, in order; empty when there's only one.
    static func normalized(_ parts: [LyricsSyllable], _ length: Int) -> [LyricsSyllable] {
        let usable = parts.filter { $0.endChar > $0.startChar && $0.startChar < length }
            .sorted { $0.startChar < $1.startChar }
        if usable.count < 2 { return [] }
        return usable.enumerated().map { i, p in
            LyricsSyllable(startMs: p.startMs, endMs: max(p.startMs, p.endMs),
                           startChar: i == 0 ? 0 : p.startChar,
                           endChar: i + 1 < usable.count ? usable[i + 1].startChar : length)
        }
    }
}

public enum Scripts {
    /// Written without spaces between words: Han, kana, CJK punctuation and full-width forms, Thai.
    public static func unspaced(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        return (0x3400...0x9FFF).contains(v) || (0x3040...0x30FF).contains(v)
            || (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0x0E00...0x0E7F).contains(v)
    }
    public static func han(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0xF900...0xFAFF).contains(v)
    }
    public static func kana(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        return (0x3040...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v)
    }
    public static func hangul(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        return (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v)
    }
}

/// Which side each line of a duet is sung from.
enum Voices {
    static func sides(_ singers: [String?], _ types: [String: String]) -> [Bool] {
        var left = true
        var last: String?
        var right = 0
        var placed = 0
        let sides: [Bool] = singers.map { singer in
            guard let singer, !singer.isEmpty else { return false }
            let type = types[singer] ?? {
                switch singer {
                case "v1000": return "group"
                case "v2000": return "other"
                default: return "person"
                }
            }()
            placed += 1
            if type == "group" { return false }
            if last == nil {
                left = type != "other"
            } else if singer != last {
                left = !left
            }
            last = singer
            if !left { right += 1 }
            return !left
        }
        if placed == 0 || Double(right) / Double(placed) < 0.85 { return sides }
        return sides.map { !$0 }
    }
}

// MARK: - ProviderText

/// Whatever a lyrics library answers, read into lyrics: Apple's TTML, QQ's and NetEase's karaoke
/// lines, enhanced LRC, LRC, or plain words, as they come or wrapped in a JSON envelope or two.
public enum ProviderText {
    private static let contentKeys = ["ttml", "ttmlContent", "lyrics", "lrc", "content", "text", "plainLyrics",
                                      "syncedLyrics", "line", "lines", "lyric", "data", "result", "response"]

    public static func parse(_ raw: String) -> Lyrics? {
        guard let unwrapped = unwrap(raw) else { return nil }
        let content = unescapeTtml(unwrapped)
        let lower = content.lowercased()
        if lower.range(of: #"<tt(?:\s|>)"#, options: .regularExpression) != nil || lower.contains("http://www.w3.org/ns/ttml") {
            let lines = Ttml.parse(content)
            return lines.contains { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } ? .synced(lines, estimated: false) : nil
        }
        if Karaoke.looksLike(content) {
            let lines = Karaoke.parse(content)
            return lines.contains { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } ? .synced(lines, estimated: false) : nil
        }
        if content.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") { return nil }
        return LrcParser.synced(content) ?? plain(content)
    }

    private static func plain(_ content: String) -> Lyrics? {
        if content.range(of: #"(?i)\b(?:lyrics? (?:not found|unavailable)|error)\b"#, options: .regularExpression) != nil {
            return nil
        }
        let filtered = content.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { $0.trimmingCharacters(in: .whitespaces).range(of: #"^\[[A-Za-z]+:.*]"#, options: .regularExpression) == nil }
            .joined(separator: "\n")
        return LrcParser.plain(filtered)
    }

    /// The lyric text out of the envelopes some libraries wrap it in.
    public static func unwrap(_ raw: String) -> String? {
        var value = raw.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("```") {
            var lines = value.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if lines.count > 1 { lines.removeFirst() }
            if lines.last?.trimmingCharacters(in: .whitespaces) == "```" { lines.removeLast() }
            value = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if value.isEmpty { return nil }
        guard let parsed = YTJson.parse(value) else { return value }
        return extract(parsed)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
    }

    private static func extract(_ element: Any) -> String? {
        if element is NSNull { return nil }
        if let s = element as? String {
            let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if let nested = YTJson.parse(text), !(nested is String) { return extract(nested) }
            return text
        }
        if let arr = element as? [Any] {
            let parts = arr.compactMap { extract($0) }
            let joined = parts.joined(separator: "\n")
            return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
        }
        if let obj = element as? [String: Any] {
            if let isError = obj["isError"], "\(isError)" == "1" || (isError as? Bool) == true { return nil }
            if let ok = obj["ok"], (ok as? Bool) == false || "\(ok)" == "false" { return nil }
            if let err = obj["error"], !(err is NSNull) {
                let text = "\(err)"
                if text != "false" && text != "\"\"" && text != "null" && text != "0" { return nil }
            }
            for key in contentKeys {
                if let value = obj[key], let got = extract(value) { return got }
            }
            if let meta = obj["metadata"] as? [String: Any] { return extract(meta) }
        }
        return nil
    }

    private static func unescapeTtml(_ value: String) -> String {
        guard value.lowercased().contains("&lt;tt") else { return value }
        return value.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// QQ's QRC and NetEase's YRC: lines and syllables as millisecond ranges, `[start,length]` and `(start,length)`.
enum Karaoke {
    private static let line = try! NSRegularExpression(pattern: #"^\[(\d{1,8}),(\d{1,8})](.*)$"#)
    private static let prefixWord = try! NSRegularExpression(pattern: #"\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)([^()]*)"#)
    private static let suffixWord = try! NSRegularExpression(pattern: #"([^()]*)\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)"#)
    private static let contentPattern = try! NSRegularExpression(pattern: #"LyricContent\s*=\s*\"([^\"]*)\""#,
                                                                 options: [.caseInsensitive])

    private static func group(_ text: String, _ match: NSTextCheckingResult, _ index: Int) -> String {
        guard match.numberOfRanges > index, let range = Range(match.range(at: index), in: text) else { return "" }
        return String(text[range])
    }

    static func looksLike(_ raw: String) -> Bool {
        for source in content(raw).split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let line = source.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = self.line.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let body = group(line, m, 3)
            let bns = body as NSString
            if prefixWord.firstMatch(in: body, range: NSRange(location: 0, length: bns.length)) != nil
                || suffixWord.firstMatch(in: body, range: NSRange(location: 0, length: bns.length)) != nil {
                return true
            }
        }
        return false
    }

    static func parse(_ raw: String) -> [SyncedLine] {
        var lines: [SyncedLine] = []
        for source in content(raw).split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let line = source.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = self.line.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let lineStart = Int64(group(line, m, 1)) ?? 0
            let lineLength = Int64(group(line, m, 2)) ?? 0
            let body = group(line, m, 3)
            let bns = body as NSString
            let brange = NSRange(location: 0, length: bns.length)
            let prefixed = Runs.words(prefixWord.findAll(in: body, range: brange).map { w in
                run(group(body, w, 3), group(body, w, 1), group(body, w, 2))
            })
            let suffixed = Runs.words(suffixWord.findAll(in: body, range: brange).map { w in
                run(group(body, w, 1), group(body, w, 2), group(body, w, 3))
            })
            let words = prefixed.reduce(0) { $0 + $1.text.count } >= suffixed.reduce(0) { $0 + $1.text.count } ? prefixed : suffixed
            if words.isEmpty { continue }
            let endMs: Int64? = lineLength > 0 ? lineStart + lineLength : nil
            lines.append(SyncedLine(startMs: min(lineStart, words[0].startMs),
                                    text: words.map(\.text).joined(separator: " "),
                                    endMs: endMs, words: words))
        }
        return LrcParser.withGaps(lines.filter { !$0.text.isEmpty }.sorted { $0.startMs < $1.startMs })
    }

    private static func run(_ text: String, _ start: String, _ length: String) -> Run {
        let s = Int64(start) ?? 0
        return Run(startMs: s, endMs: s + (Int64(length) ?? 0), raw: decode(text))
    }

    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func content(_ raw: String) -> String {
        let ns = raw as NSString
        guard let m = contentPattern.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) else { return raw }
        return decode(group(raw, m, 1))
    }
}

// MARK: - Minimal XML tree (TTML)

/// A tiny namespace-unaware XML reader for untrusted TTML: no DTDs, no external loads, no errors escaped.
enum XMLTree {
    indirect enum Child {
        case element(Node)
        case text(String)
    }
    final class Node {
        let name: String
        var attributes: [String: String]
        var children: [Child]
        init(name: String, attributes: [String: String], children: [Child] = []) {
            self.name = name; self.attributes = attributes; self.children = children
        }
        func attr(_ name: String) -> String {
            if let v = attributes[name] { return v }
            let local = name.split(separator: ":").last.map(String.init) ?? name
            for (key, value) in attributes where key == local || key.split(separator: ":").last.map(String.init) == local {
                return value
            }
            return ""
        }
        var textContent: String {
            children.map { child -> String in
                switch child {
                case .text(let t): return t
                case .element(let e): return e.textContent
                }
            }.joined()
        }
        /// Every element with this tag, in document order (including the node itself if it matches).
        func descendants(named tag: String) -> [Node] {
            var out: [Node] = []
            if name == tag { out.append(self) }
            for child in children {
                if case .element(let e) = child { out.append(contentsOf: e.descendants(named: tag)) }
            }
            return out
        }
    }

    static func parse(_ xml: String) -> Node? {
        guard !xml.contains("<!DOCTYPE") && !xml.contains("<!ENTITY") else { return nil }
        var chars = Array(xml)
        var i = 0
        var stack: [Node] = []
        var root: Node?
        func parseAttributes(_ s: String) -> [String: String] {
            var attrs: [String: String] = [:]
            let pattern = try! NSRegularExpression(pattern: "([A-Za-z_:][A-Za-z0-9_.:-]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)')")
            let ns = s as NSString
            for m in pattern.findAll(in: s, range: NSRange(location: 0, length: ns.length)) {
                let name = ns.substring(with: m.range(at: 1))
                let value = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : ns.substring(with: m.range(at: 4))
                attrs[name] = decodeEntities(value)
            }
            return attrs
        }
        while i < chars.count {
            if chars[i] == "<" {
                guard let close = chars[i...].firstIndex(of: ">") else { break }
                var tagText = String(chars[(i + 1)..<close])
                i = close + 1
                if tagText.hasPrefix("?") || tagText.hasPrefix("!") { continue }
                if tagText.hasPrefix("/") {
                    guard let node = stack.last else { continue }
                    stack.removeLast()
                    if let parent = stack.last {
                        parent.children.append(.element(node))
                    } else {
                        root = node
                    }
                    continue
                }
                var selfClosing = false
                if tagText.hasSuffix("/") { selfClosing = true; tagText.removeLast() }
                let namePart = tagText.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
                let attrPart = String(tagText.dropFirst(namePart.count))
                let node = Node(name: namePart, attributes: parseAttributes(attrPart))
                if selfClosing {
                    if let parent = stack.last { parent.children.append(.element(node)) } else { root = node }
                } else {
                    stack.append(node)
                }
            } else {
                guard let next = chars[i...].firstIndex(of: "<") else {
                    let text = String(chars[i...])
                    if let parent = stack.last { parent.children.append(.text(decodeEntities(text))) }
                    break
                }
                let text = String(chars[i..<next])
                if let parent = stack.last, !text.isEmpty {
                    parent.children.append(.text(decodeEntities(text)))
                }
                i = next
            }
        }
        return root
    }

    private static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
