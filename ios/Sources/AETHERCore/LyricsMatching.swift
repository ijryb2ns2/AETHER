// LyricsMatching.swift — AETHERCore
// Whether a provider's lyrics belong to the song playing (core/lyrics LyricsMatcher.kt +
// matching/TrackNormalizer.kt, Version.kt, VersionLexicon.kt). Conservative by design: no lyrics
// beat another recording's lyrics.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER / PODIUM).

import Foundation

public enum VersionTag: String, Sendable, Hashable, CaseIterable {
    case live, remix, acoustic, instrumental, karaoke, aCapella = "a_cappella", cover, demo
    case reRecording = "re_recording", spedUp = "sped_up", slowed, reverb, nightcore, extended
    case radioEdit = "radio_edit", singleEdit = "single_edit", mono, orchestral, medley, mashup
    case reprise, musicVideoAudio = "music_video_audio"
}

public enum VariantNote: String, Sendable, Hashable {
    case remaster, originalMix = "original_mix", albumVersion = "album_version"
}

public enum Explicitness: Sendable { case explicit, clean, notExplicit, unknown }

public struct VersionInfo: Sendable, Equatable {
    public var identityKey: String = ""
    public var tags: Set<VersionTag> = []
    public var variants: Set<VariantNote> = []
    public var versionDetail: String = ""
    public var packaging: [String] = []
    public static let unknown = VersionInfo()
}

public enum TrackNormalizer {
    public struct TitleAnalysis: Sendable {
        public let version: VersionInfo
        public let baseTitle: String
        public let featuredArtists: [String]
        public let explicitnessHint: Explicitness?
    }

    private static let leadingBracket = try! NSRegularExpression(pattern: #"^[(\[]([^()\[\]]+)[)\]]\s*(?=\S)"#)
    private static let bracketed = try! NSRegularExpression(pattern: #"[(\[{]([^()\[\]{}]*)[)\]}]"#)
    private static let dashSeparator = try! NSRegularExpression(pattern: #"\s+-\s+"#)
    private static let featuringInline = try! NSRegularExpression(pattern: #"\s(feat\.?|ft\.?|featuring)\s+(.+)$"#, options: [.caseInsensitive])
    private static let featuringSegment = try! NSRegularExpression(pattern: #"^(feat\.?|ft\.?|featuring|with)\s+(.+)$"#, options: [.caseInsensitive])
    private static let nonWord = try! NSRegularExpression(pattern: #"[^\p{L}\p{M}\p{N}]+"#)

    private static func groups(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
    }

    public static func analyze(_ rawTitle: String, artistDisplay: String = "") -> TitleAnalysis {
        let title = clean(rawTitle)
        var tags: Set<VersionTag> = []
        var variants: Set<VariantNote> = []
        var packaging: [String] = []
        var featured: [String] = []
        var explicitness: Explicitness?

        // 1. Leading bracket = identity: "(I Can't Get No) Satisfaction".
        var remaining = title
        var leadingIdentity = ""
        if let m = groups(leadingBracket, remaining), m.count > 1, let full = leadingBracket.firstMatch(in: remaining, range: NSRange(remaining.startIndex..., in: remaining)) {
            leadingIdentity = m[1]
            if let range = Range(full.range, in: remaining) {
                remaining = String(remaining[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        // 2. Pull out bracketed segments anywhere after the start.
        var segments: [String] = []
        var guardCount = 0
        while guardCount < 8 {
            guardCount += 1
            guard let full = bracketed.firstMatch(in: remaining, range: NSRange(remaining.startIndex..., in: remaining)),
                  let range = Range(full.range, in: remaining) else { break }
            let seg = String(remaining[range]).dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            segments.append(String(seg))
            remaining = (String(remaining[..<range.lowerBound]) + " " + String(remaining[range.upperBound...])).trimmingCharacters(in: .whitespaces)
        }
        // 3. Dash-suffixed segments.
        let dashParts = Self.split(remaining, on: dashSeparator)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var base = dashParts.first ?? ""
        var tail = Array(dashParts.dropFirst())
        if let firstTail = tail.first, !artistDisplay.trimmingCharacters(in: .whitespaces).isEmpty,
           ArtistNames.normalize(base) == ArtistNames.normalize(artistDisplay) {
            base = firstTail
            tail = Array(tail.dropFirst())
        }
        // 4. "feat." inside the base title.
        if let full = featuringInline.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)),
           let range = Range(full.range, in: base) {
            let artists = String(base[range]).replacingOccurrences(of: #"^\s(feat\.?|ft\.?|featuring)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            featured += ArtistNames.split(artists)
            base = String(base[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }

        var identityExtra: [String] = []
        var versionDetails: [String] = []
        func classify(_ segment: String, fromDash: Bool) {
            let seg = segment.trimmingCharacters(in: .whitespaces)
            if seg.isEmpty { return }
            if let m = groups(featuringSegment, seg), m.count > 2 {
                featured += ArtistNames.split(m[2])
                return
            }
            switch VersionLexicon.classify(seg) {
            case .version(let t, let v, let e, _):
                tags.formUnion(t)
                variants.formUnion(v)
                if let e { explicitness = e }
                if !t.isEmpty { versionDetails.append(identityKey(seg)) }
            case .identity:
                identityExtra.append(seg)
            case .packaging:
                if fromDash { identityExtra.append(seg) } else { packaging.append(seg) }
            }
        }
        segments.forEach { classify($0, fromDash: false) }
        tail.forEach { classify($0, fromDash: true) }

        let identityText = [leadingIdentity, base, identityExtra.joined(separator: " ")]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: " ")
        let displayBase = [leadingIdentity.isEmpty ? nil : "(\(leadingIdentity))", base]
            .compactMap { $0 }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return TitleAnalysis(
            version: VersionInfo(identityKey: identityKey(identityText), tags: tags, variants: variants,
                                 versionDetail: versionDetails.sorted().joined(separator: " | "),
                                 packaging: packaging),
            baseTitle: displayBase.isEmpty ? title : displayBase,
            featuredArtists: featured.deduplicated(),
            explicitnessHint: explicitness)
    }

    /// Comparison key for the identity part of a title: case-folded, Latin diacritics folded, punctuation
    /// removed, "&" → "and", "pt." → "part".
    public static func identityKey(_ text: String) -> String {
        let folded = foldLatinDiacritics(clean(text)).lowercased().replacingOccurrences(of: "&", with: " and ")
        let ns = folded as NSString
        let words = nonWord.matches(in: folded, range: NSRange(location: 0, length: ns.length)).isEmpty
            ? folded
            : nonWord.stringByReplacingMatches(in: folded, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        return words.split(whereSeparator: { $0.isWhitespace })
            .map { $0 == "pt" ? "part" : String($0) }
            .joined(separator: " ")
    }

    /// NFKC, unified quotes/dashes, collapsed whitespace.
    public static func clean(_ text: String) -> String {
        var s = text.precomposedStringWithCompatibilityMapping
        for q in ["‘", "’", "‚", "‛", "′", "´", "`"] { s = s.replacingOccurrences(of: q, with: "'") }
        for q in ["“", "”", "„", "‟", "″"] { s = s.replacingOccurrences(of: q, with: "\"") }
        for d in ["‐", "‑", "‒", "–", "—", "―", "−"] { s = s.replacingOccurrences(of: d, with: "-") }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the scalars are the Latin alphabet's: ASCII letters, Latin-1 and extended-A/B,
    /// the extra Vietnamese block, extended-C/D and the ligatures. `properties.script` is not in
    /// the standard library, so the ranges are spelled out.
    private static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0041...0x005A, 0x0061...0x007A, 0x00C0...0x024F,
             0x1E00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF, 0xFB00...0xFB06:
            return true
        default:
            return false
        }
    }

    /// `text` cut at every match of `regex`, the way Kotlin's `split(Regex)` does it.
    private static func split(_ text: String, on regex: NSRegularExpression) -> [String] {
        let ns = text as NSString
        var parts: [String] = []
        var start = 0
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: start))
        return parts
    }

    static func foldLatinDiacritics(_ text: String) -> String {
        let decomposed = text.decomposedStringWithCanonicalMapping
        var out = ""
        var lastBaseIsLatin = false
        for ch in decomposed {
            if ch.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .nonspacingMark }) {
                if !lastBaseIsLatin { out.append(ch) }
            } else {
                out.append(ch)
                if let scalar = ch.unicodeScalars.first {
                    lastBaseIsLatin = Self.isLatin(scalar)
                } else {
                    lastBaseIsLatin = false
                }
            }
        }
        return out.precomposedStringWithCanonicalMapping
    }
}

public enum ArtistNames {
    private static let punct = try! NSRegularExpression(pattern: #"[^\p{L}\p{M}\p{N}\s]"#)
    private static let separators = try! NSRegularExpression(
        pattern: #"\s*(?:,|;|/|\s&\s|\sx\s|\s×\s|\svs\.?\s|\sfeat\.?\s|\sft\.?\s|\sfeaturing\s|\swith\s)\s*"#,
        options: [.caseInsensitive])
    private static let aliased = try! NSRegularExpression(pattern: #"(.+?)\s*[(（\[]([^()（）\[\]]+)[)）\]]"#)

    /// Comparable form of one artist name. Does not split: "Simon & Garfunkel" stays one name.
    public static func normalize(_ name: String) -> String {
        var folded = TrackNormalizer.foldLatinDiacritics(TrackNormalizer.clean(name)).lowercased()
            .replacingOccurrences(of: "&", with: " and ")
        let ns = folded as NSString
        folded = punct.stringByReplacingMatches(in: folded, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        folded = folded.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if folded.hasPrefix("the ") { folded = String(folded.dropFirst(4)) }
        return folded.trimmingCharacters(in: .whitespaces)
    }

    /// Split a display credit like "A, B & C feat. D" into names.
    public static func split(_ display: String) -> [String] {
        let ns = display as NSString
        let matches = separators.matches(in: display, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        var start = 0
        for m in matches {
            parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: start))
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Every comparable form of a credit: the full normalized string and each split name (names of
    /// at least two characters).
    public static func comparableForms(_ display: String) -> Set<String> {
        let full = normalize(display)
        let parts = split(display).flatMap(withAlias).map(normalize).filter { $0.count >= 2 }
        var out = Set(parts)
        if !full.isEmpty { out.insert(full) }
        return out
    }

    private static func withAlias(_ name: String) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let ns = trimmed as NSString
        guard let m = aliased.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return [trimmed] }
        return [trimmed, ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2))]
    }
}

public enum VersionLexicon {
    public enum Classification: Sendable {
        case version(tags: Set<VersionTag>, variants: Set<VariantNote>, explicitness: Explicitness?, detail: String)
        case identity
        case packaging
    }

    private static let identityPattern = try! NSRegularExpression(
        pattern: #"^(part|vol|volume|no|number|chapter|movement|mvt|act)\s+([0-9]+|[ivxlc]+)$|^([0-9]{1,2}|[ivx]{1,4})$"#)
    private static let possessiveVersion = try! NSRegularExpression(pattern: #"\b\w+'s version\b"#)

    public static func classify(_ segment: String) -> Classification {
        let text = TrackNormalizer.identityKey(segment)
        if text.isEmpty { return .packaging }
        let words = Set(text.split(separator: " ").map(String.init))
        func has(_ w: String...) -> Bool { w.allSatisfy { words.contains($0) } }
        func hasAny(_ w: String...) -> Bool { w.contains { words.contains($0) } }

        if identityPattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            return .identity
        }
        var tags: Set<VersionTag> = []
        var variants: Set<VariantNote> = []
        var explicitness: Explicitness?

        if words.contains("explicit") { explicitness = .explicit }
        if words.contains("clean") { explicitness = .clean }

        if hasAny("live", "concert", "unplugged") { tags.insert(.live) }
        if hasAny("acoustic", "unplugged", "stripped") { tags.insert(.acoustic) }

        let mixQualifiers: Set<String> = ["original", "radio", "extended", "album", "single", "clean", "explicit"]
        if hasAny("remix", "remixed", "rmx", "rework", "reworked", "refix", "bootleg", "flip", "vip", "dub", "mixed") {
            tags.insert(.remix)
        } else if words.contains("mix") && !words.contains(where: { mixQualifiers.contains($0) }) {
            tags.insert(.remix)
        }
        if hasAny("instrumental", "inst", "instr") { tags.insert(.instrumental) }
        if words.contains("karaoke") || has("backing", "track") || has("minus", "one") { tags.insert(.karaoke) }
        if hasAny("acapella", "acappella") || has("a", "cappella") || has("vocals", "only") || has("vocal", "only") {
            tags.insert(.aCapella)
        }
        if hasAny("cover", "covered") { tags.insert(.cover) }
        if words.contains("demo") { tags.insert(.demo) }
        if hasAny("rerecorded", "rerecording") || has("re", "recorded") || has("re", "recording")
            || possessiveVersion.firstMatch(in: segment.lowercased(), range: NSRange(segment.lowercased().startIndex..., in: segment.lowercased())) != nil {
            tags.insert(.reRecording)
        }
        if has("sped", "up") || has("speed", "up") || words.contains("spedup") { tags.insert(.spedUp) }
        if words.contains("slowed") { tags.insert(.slowed) }
        if words.contains("reverb") { tags.insert(.reverb) }
        if words.contains("nightcore") { tags.insert(.nightcore) }
        if words.contains("extended") { tags.insert(.extended) }
        if words.contains("radio") && hasAny("edit", "version", "mix", "cut") { tags.insert(.radioEdit) }
        if words.contains("single") && hasAny("version", "edit", "mix") { tags.insert(.singleEdit) }
        if text == "edit" || has("short", "version") { tags.insert(.singleEdit) }
        if words.contains("mono") { tags.insert(.mono) }
        if hasAny("orchestral", "symphonic", "orchestra") { tags.insert(.orchestral) }
        if words.contains("medley") { tags.insert(.medley) }
        if words.contains("mashup") || has("mash", "up") { tags.insert(.mashup) }
        if words.contains("reprise") { tags.insert(.reprise) }
        if words.contains("video") && !hasAny("lyric", "lyrics", "visualizer", "visualiser") { tags.insert(.musicVideoAudio) }

        if words.contains(where: { $0.hasPrefix("remaster") }) { variants.insert(.remaster) }
        if has("original", "mix") { variants.insert(.originalMix) }
        if (has("album", "version") || has("lp", "version") || has("original", "version")) && !tags.contains(.reRecording) {
            variants.insert(.albumVersion)
        }
        if tags.isEmpty && variants.isEmpty && explicitness == nil { return .packaging }
        return .version(tags: tags, variants: variants, explicitness: explicitness, detail: text)
    }
}

public enum LyricsMatcher {
    public static let durationToleranceMs: Int64 = 3_000

    public struct Candidate: Sendable {
        public let title: String
        public let artist: String
        public let album: String?
        public let durationMs: Int64?
        public init(title: String, artist: String, album: String? = nil, durationMs: Int64? = nil) {
            self.title = title; self.artist = artist; self.album = album; self.durationMs = durationMs
        }
    }

    public static func matches(_ request: LyricsRequest, _ candidate: Candidate) -> Bool {
        let want = TrackNormalizer.analyze(request.title, artistDisplay: request.artist)
        let have = TrackNormalizer.analyze(candidate.title, artistDisplay: candidate.artist)
        if want.version.identityKey.isEmpty || want.version.identityKey != have.version.identityKey { return false }
        if want.version.tags != have.version.tags { return false }
        let artistsWanted = ArtistNames.comparableForms(request.artist)
        let artistsFound = ArtistNames.comparableForms(candidate.artist)
        if artistsWanted.isEmpty || artistsWanted.isDisjoint(with: artistsFound) { return false }
        if let a = request.durationMs, a > 0, let b = candidate.durationMs, b > 0, abs(a - b) > durationToleranceMs {
            return false
        }
        return true
    }

    /// The best of several candidates: a match, preferring the closest length, then the same album.
    public static func best<T>(_ request: LyricsRequest, _ candidates: [T], describe: (T) -> Candidate) -> T? {
        let matching = candidates.filter { matches(request, describe($0)) }
        return matching.min { a, b in
            let da = request.durationMs.flatMap { d in describe(a).durationMs.map { abs($0 - d) } } ?? Int64.max
            let db = request.durationMs.flatMap { d in describe(b).durationMs.map { abs($0 - d) } } ?? Int64.max
            if da != db { return da < db }
            let sa = (request.album != nil && describe(a).album?.lowercased() == request.album?.lowercased()) ? 0 : 1
            let sb = (request.album != nil && describe(b).album?.lowercased() == request.album?.lowercased()) ? 0 : 1
            return sa < sb
        }
    }
}

extension Array where Element: Hashable {
    func deduplicated() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
