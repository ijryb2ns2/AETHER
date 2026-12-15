// EqText.swift — AETHERCore
// Equaliser profiles as other software writes them: parametric ("Filter 1: ON PK Fc 105 Hz Gain -3 dB
// Q 0.7", from AutoEq, squig.link, Equalizer APO, Peace) and graphic ("GraphicEQ: 20 -1; 22 0.4",
// from AutoEq and Wavelet), plus the app's own tunings and the headphones file it ships with.
// Port of core/model Equaliser.kt (EqProfile, EqKind, EqTunings, EqText, EqMath's derived parts).
// Nothing here throws, and every number is kept within what a filter can sensibly do.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

public enum EqKind: String, Codable, Sendable {
    case tuning, headphones, imported
}

/// A way of shaping the sound: `filters`, in order. `group` is a headphone's maker.
public struct EqProfile: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let kind: EqKind
    public let filters: [EqFilter]
    public let group: String?
    public let detail: String?

    public init(id: String, name: String, kind: EqKind, filters: [EqFilter], group: String? = nil, detail: String? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.filters = filters
        self.group = group; self.detail = detail
    }

    /// Whether it changes anything at all.
    public var shaping: Bool {
        filters.contains { $0.shape == .lowPass || $0.shape == .highPass || abs($0.gainDb) >= 0.05 }
    }
}

extension EqFilter: Codable {}

public enum EqMathCurve {
    private static let drawnAt = 48_000.0
    private static let lowest = 20.0
    private static let highest = 20_000.0

    private static func usable(_ filters: [EqFilter], fs: Double) -> [EqFilter] {
        filters.filter { $0.hz < fs * 0.45 }
    }

    /// The cascade's highest gain, in dB, over what can be heard: what has to come off first, so a boost can't clip.
    public static func peakDb(_ filters: [EqFilter], fs: Double = 48_000) -> Double {
        let here = usable(filters, fs: fs)
        if here.isEmpty { return 0 }
        let c = here.map { EqMath.coefficients($0, fs: fs) }
        let top = min(highest, fs * 0.49)
        let curve = (0..<128).map { lowest * pow(top / lowest, Double($0) / 127.0) }
        let points = curve + here.map { $0.hz }
        return points.map { f in c.reduce(0) { $0 + EqMath.responseDb($1, hz: f, fs: fs) } }.max() ?? 0
    }

    /// The curve in dB at `points` places, evenly along a logarithmic 20 Hz to 20 kHz.
    public static func curve(_ filters: [EqFilter], points: Int) -> [Float] {
        let c = usable(filters, fs: drawnAt).map { EqMath.coefficients($0, fs: drawnAt) }
        if points <= 0 { return [] }
        return (0..<points).map { i in
            let f = lowest * pow(highest / lowest, Double(i) / max(Double(points - 1), 1))
            return Float(c.reduce(0) { $0 + EqMath.responseDb($1, hz: f, fs: drawnAt) })
        }
    }

    /// Where `hz` is along `curve`'s width, 0 to 1.
    public static func across(_ hz: Float) -> Float {
        Float(log(Double(hz) / lowest) / log(highest / lowest))
    }
}

/// The ones that come with the app. Plain curves, each one idea.
public enum EqTunings {
    private static func low(_ hz: Double, _ db: Double) -> EqFilter { EqFilter(shape: .lowShelf, hz: hz, gainDb: db, q: 0.7) }
    private static func high(_ hz: Double, _ db: Double) -> EqFilter { EqFilter(shape: .highShelf, hz: hz, gainDb: db, q: 0.7) }
    private static func peak(_ hz: Double, _ db: Double, _ q: Double) -> EqFilter { EqFilter(shape: .peak, hz: hz, gainDb: db, q: q) }
    private static func tuning(_ key: String, _ name: String, _ detail: String, _ filters: [EqFilter]) -> EqProfile {
        EqProfile(id: "tuning:\(key)", name: name, kind: .tuning, filters: filters, detail: detail)
    }

    public static let flat = tuning("flat", "Flat", "The music as it was mastered", [])
    public static let all: [EqProfile] = [
        flat,
        tuning("bass", "Bass", "Weight underneath, nothing else moved", [low(120, 6)]),
        tuning("warm", "Warm", "A fuller body and a softer top", [low(180, 2.5), high(7_000, -3)]),
        tuning("vocal", "Vocal", "Voices brought forward",
               [low(90, -2), peak(350, -1.5, 1), peak(2_800, 3.5, 0.9), peak(8_000, 1, 1)]),
        tuning("bright", "Bright", "More air and detail", [peak(250, -1, 1), high(5_500, 4.5)]),
        tuning("loud", "Quiet room", "Bass and treble lifted, for listening low",
               [low(90, 5), peak(1_000, -2, 0.7), high(9_000, 4)]),
        tuning("soft", "Late night", "Easier on the ears", [low(80, -2.5), peak(3_200, -2.5, 1), high(9_000, -2)])
    ]
}

public enum EqText {
    private static let mostFilters = 32
    private static let longestText = 512 * 1024
    private static let mostPoints = 4_096

    private static let heading = try! NSRegularExpression(pattern: #"(?i)^filter\s*\d*\s*:\s*(on|off)\s+([a-z]+)"#)
    private static let centre = try! NSRegularExpression(pattern: #"(?i)\bfc\s+([0-9]+(?:[.,][0-9]+)?)\s*(k?)hz"#)
    private static let gain = try! NSRegularExpression(pattern: #"(?i)\bgain\s+([-+]?[0-9]+(?:[.,][0-9]+)?)\s*db"#)
    private static let width = try! NSRegularExpression(pattern: #"(?i)\bq\s+([0-9]+(?:[.,][0-9]+)?)"#)
    private static let spaces = try! NSRegularExpression(pattern: #"\s+"#)

    private static func group(_ text: String, _ regex: NSRegularExpression, _ index: Int) -> String? {
        guard let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > index, let r = Range(m.range(at: index), in: text) else { return nil }
        return String(text[r])
    }

    /// The filters `text` describes, or nil if it isn't a profile.
    public static func parse(_ text: String) -> [EqFilter]? {
        if text.count > longestText { return nil }
        var filters: [EqFilter] = []
        var graphic: [(Double, Double)] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("graphiceq") {
                let body = line.contains(":") ? String(line[line.firstIndex(of: ":")!...].dropFirst()) : ""
                graphic = points(body)
            } else if line.lowercased().hasPrefix("filter") && filters.count < mostFilters {
                if let filter = filterOf(line) { filters.append(filter) }
            }
        }
        if !filters.isEmpty { return filters }
        if graphic.count >= 2 { return fitted(graphic) }
        return nil
    }

    private static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private static func filterOf(_ line: String) -> EqFilter? {
        guard let state = group(line, heading, 1), let shapeName = group(line, heading, 2) else { return nil }
        if state.lowercased() == "off" { return nil }
        let shape: EqShape
        switch shapeName.uppercased() {
        case "PK", "PEQ", "PEAK", "PEAKING", "MODAL": shape = .peak
        case "LSC", "LS", "LSQ", "LOWSHELF": shape = .lowShelf
        case "HSC", "HS", "HSQ", "HIGHSHELF": shape = .highShelf
        case "LP", "LPQ", "LOWPASS": shape = .lowPass
        case "HP", "HPQ", "HIGHPASS": shape = .highPass
        default: return nil
        }
        guard let fc = group(line, centre, 1), let hzRaw = number(fc) else { return nil }
        let khz = group(line, centre, 2) ?? ""
        let hz = hzRaw * (khz.isEmpty ? 1 : 1_000)
        let gainDb = group(line, gain, 1).flatMap(number) ?? 0
        let q = group(line, width, 1).flatMap(number) ?? (shape == .peak ? 1.41 : 0.707)
        return EqFilter(shape: shape, hz: min(max(hz, 10), 24_000), gainDb: min(max(gainDb, -24), 24),
                        q: min(max(q, 0.05), 30))
    }

    private static func points(_ list: String) -> [(Double, Double)] {
        var seen = Set<Double>()
        var out: [(Double, Double)] = []
        for pair in list.split(separator: ";").prefix(mostPoints) {
            let parts = pair.trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 2, let hz = number(parts[0]), let db = number(parts[1]) else { continue }
            guard hz > 0, hz.isFinite, db.isFinite else { continue }
            if seen.insert(hz).inserted {
                out.append((hz, min(max(db, -40), 40)))
            }
        }
        // Sorted by frequency; duplicate frequencies keep the first as the Kotlin distinctBy does.
        return out.sorted { $0.0 < $1.0 }
    }

    /// A graphic curve as filters: twenty half-octave peaks, nudged until together they sit on it. Measured from 1 kHz.
    private static func fitted(_ curve: [(Double, Double)]) -> [EqFilter] {
        func at(_ hz: Double) -> Double {
            guard let after = curve.firstIndex(where: { $0.0 >= hz }) else { return curve.last?.1 ?? 0 }
            if after == 0 { return curve[0].1 }
            let (f0, g0) = curve[after - 1]
            let (f1, g1) = curve[after]
            return g0 + (g1 - g0) * log(hz / f0) / log(f1 / f0)
        }
        let level = at(1_000)
        let rate = 48_000.0
        let centres = (0..<20).map { 25.0 * pow(16_000.0 / 25.0, Double($0) / 19.0) }
        let wanted = centres.map { at($0) - level }
        var gains = wanted
        func filters() -> [EqFilter] {
            centres.indices.map { EqFilter(shape: .peak, hz: centres[$0], gainDb: gains[$0], q: 2) }
        }
        for _ in 0..<24 {
            let c = filters().map { EqMath.coefficients($0, fs: rate) }
            for i in centres.indices {
                let now = c.reduce(0) { $0 + EqMath.responseDb($1, hz: centres[i], fs: rate) }
                gains[i] = min(max(gains[i] + (wanted[i] - now) * 0.6, -24), 24)
            }
        }
        return filters()
    }

    // MARK: The headphones file the app ships with

    /// One entry of `eq_headphones.json`: `{ b, n, by, f: [[shape, hz, gain, q], …] }`.
    public static func parseHeadphones(_ json: Any) -> [EqProfile] {
        let array: [Any]
        if let a = json as? [Any] {
            array = a
        } else if let obj = json as? [String: Any], let a = obj["headphones"] as? [Any] {
            array = a
        } else {
            return []
        }
        var out: [EqProfile] = []
        for entry in array {
            guard let obj = entry as? [String: Any] else { continue }
            let brand = YTJson.str(obj["b"])?.trimmingCharacters(in: .whitespaces) ?? ""
            let name = YTJson.str(obj["n"])?.trimmingCharacters(in: .whitespaces) ?? ""
            let by = YTJson.str(obj["by"])?.trimmingCharacters(in: .whitespaces)
            if name.isEmpty { continue }
            let filters: [EqFilter] = (obj["f"] as? [Any] ?? []).compactMap { item in
                guard let row = item as? [Any], row.count >= 2 else { return nil }
                let shapeName = (YTJson.str(row[0]) ?? "").lowercased()
                let shape: EqShape
                switch shapeName {
                case "lowshelf", "lowshelf", "ls", "lsc": shape = .lowShelf
                case "highshelf", "hs", "hsc": shape = .highShelf
                case "lowpass", "lp": shape = .lowPass
                case "highpass", "hp": shape = .highPass
                default: shape = .peak
                }
                guard let hz = (row[1] as? NSNumber)?.doubleValue, hz > 0 else { return nil }
                let gain = (row.count > 2 ? (row[2] as? NSNumber)?.doubleValue : nil) ?? 0
                let q = (row.count > 3 ? (row[3] as? NSNumber)?.doubleValue : nil) ?? 0.707
                return EqFilter(shape: shape, hz: min(max(hz, 10), 24_000), gainDb: min(max(gain, -24), 24),
                                q: min(max(q, 0.05), 30))
            }
            let id = "headphones:" + (brand + " " + name).lowercased()
                .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            out.append(EqProfile(id: id, name: name, kind: .headphones, filters: filters,
                                 group: brand.isEmpty ? by : brand, detail: by))
        }
        return out
    }
}

/// What the listener has kept: imported files (their text) beside the profile chosen.
public enum EqStore {
    /// The id an imported profile gets: `imported:<UUID>`.
    public static func importedId(_ uuid: String = UUID().uuidString) -> String { "imported:\(uuid)" }

    /// A profile read from an imported file, or nil when the text isn't one.
    public static func importedProfile(name: String, text: String, id: String? = nil) -> EqProfile? {
        guard let filters = EqText.parse(text) else { return nil }
        return EqProfile(id: id ?? importedId(), name: name, kind: .imported, filters: filters)
    }
}
