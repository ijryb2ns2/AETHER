// Equaliser.swift — AETHERCore
// Android's equaliser is a parametric one: profiles are lists of RBJ "cookbook" biquads
// (peak, low shelf, high shelf, low pass, high pass), and the same filters both shape the sound
// and draw the curve. This is that model and that arithmetic, so the shape a listener picks is
// the shape AETHER draws and the shape the engine is asked for.
// GPL-3.0 — AETHER.

import Foundation

public enum EQShape: String, Codable, Sendable, CaseIterable {
    case peak
    case lowShelf
    case highShelf
    case lowPass
    case highPass

    public var title: String {
        switch self {
        case .peak: return "Peak"
        case .lowShelf: return "Low shelf"
        case .highShelf: return "High shelf"
        case .lowPass: return "Low pass"
        case .highPass: return "High pass"
        }
    }
}

/// One biquad: where it works, how much, and how wide.
public struct EQFilter: Codable, Hashable, Sendable {
    public var shape: EQShape
    public var hz: Double
    public var gainDb: Double
    public var q: Double

    public init(shape: EQShape, hz: Double, gainDb: Double = 0, q: Double = 0.707) {
        self.shape = shape
        self.hz = hz
        self.gainDb = gainDb
        self.q = q
    }
}

/// A way of shaping the sound: `filters`, in order.
public struct EQProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// What it is for, in one line.
    public var detail: String?
    public var filters: [EQFilter]

    public init(id: String, name: String, detail: String? = nil, filters: [EQFilter]) {
        self.id = id
        self.name = name
        self.detail = detail
        self.filters = filters
    }

    /// Whether it changes anything at all.
    public var shaping: Bool {
        filters.contains { $0.shape == .lowPass || $0.shape == .highPass || abs($0.gainDb) >= 0.05 }
    }
}

/// The filters' sums — the same ones for the sound and for the drawing of it.
public enum EQMath {
    /// The rate the curve is drawn at, and the rate the answers are given for unless told otherwise.
    public static let drawnAt = 48_000.0
    public static let lowest = 20.0
    public static let highest = 20_000.0

    /// RBJ cookbook biquads, normalised: b0, b1, b2, a1, a2.
    public static func coefficients(_ filter: EQFilter, sampleRate fs: Double = drawnAt) -> [Double] {
        let w = 2 * Double.pi * filter.hz / fs
        let c = cos(w)
        let alpha = sin(w) / (2 * max(filter.q, 0.0001))
        let a = pow(10, filter.gainDb / 40)
        let shelf = 2 * a.squareRoot() * alpha
        let raw: [Double]
        switch filter.shape {
        case .peak:
            raw = [1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a]
        case .lowShelf:
            raw = [
                a * ((a + 1) - (a - 1) * c + shelf),
                2 * a * ((a - 1) - (a + 1) * c),
                a * ((a + 1) - (a - 1) * c - shelf),
                (a + 1) + (a - 1) * c + shelf,
                -2 * ((a - 1) + (a + 1) * c),
                (a + 1) + (a - 1) * c - shelf,
            ]
        case .highShelf:
            raw = [
                a * ((a + 1) + (a - 1) * c + shelf),
                -2 * a * ((a - 1) + (a + 1) * c),
                a * ((a + 1) + (a - 1) * c - shelf),
                (a + 1) - (a - 1) * c + shelf,
                2 * ((a - 1) - (a + 1) * c),
                (a + 1) - (a - 1) * c - shelf,
            ]
        case .lowPass:
            raw = [(1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha]
        case .highPass:
            raw = [(1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha]
        }
        let a0 = raw[3]
        return [raw[0] / a0, raw[1] / a0, raw[2] / a0, raw[4] / a0, raw[5] / a0]
    }

    /// One biquad's gain at `hz`, in dB.
    public static func responseDb(_ c: [Double], hz: Double, sampleRate fs: Double = drawnAt) -> Double {
        let w = 2 * Double.pi * hz / fs
        let cw = cos(w)
        let sw = sin(w)
        let c2w = cos(2 * w)
        let s2w = sin(2 * w)
        let numRe = c[0] + c[1] * cw + c[2] * c2w
        let numIm = c[1] * sw + c[2] * s2w
        let denRe = 1 + c[3] * cw + c[4] * c2w
        let denIm = c[3] * sw + c[4] * s2w
        let num = numRe * numRe + numIm * numIm
        let den = denRe * denRe + denIm * denIm
        return 10 * log10(max(num / den, 1e-12))
    }

    private static func usable(_ filters: [EQFilter], sampleRate fs: Double) -> [EQFilter] {
        filters.filter { $0.hz < fs * 0.45 }
    }

    /// The cascade's highest gain, in dB, over what can be heard: what has to come off first so a
    /// boost cannot clip.
    public static func peakDb(_ filters: [EQFilter], sampleRate fs: Double = drawnAt) -> Double {
        let here = usable(filters, sampleRate: fs)
        guard !here.isEmpty else { return 0 }
        let c = here.map { coefficients($0, sampleRate: fs) }
        let top = min(highest, fs * 0.49)
        var points = (0..<128).map { lowest * pow(top / lowest, Double($0) / 127) }
        points.append(contentsOf: here.map(\.hz))
        return points.map { hz in c.reduce(0) { $0 + responseDb($1, hz: hz, sampleRate: fs) } }.max() ?? 0
    }

    /// The curve in dB at `points` places, evenly along a logarithmic 20 Hz to 20 kHz.
    public static func curve(_ filters: [EQFilter], points: Int) -> [Double] {
        guard points > 1 else { return [] }
        let c = usable(filters, sampleRate: drawnAt).map { coefficients($0, sampleRate: drawnAt) }
        return (0..<points).map { index in
            let hz = lowest * pow(highest / lowest, Double(index) / Double(points - 1))
            return c.reduce(0) { $0 + responseDb($1, hz: hz) }
        }
    }

    /// Where `hz` sits along the drawn width, 0 to 1.
    public static func across(hz: Double) -> Double {
        log(max(hz, lowest) / lowest) / log(highest / lowest)
    }

    /// A filter's width in octaves, which is what the platform's equaliser wants instead of Q.
    public static func bandwidthOctaves(q: Double) -> Double {
        let clamped = min(max(q, 0.05), 30)
        return 2 / log(2.0) * asinh(1 / (2 * clamped))
    }
}

/// The tunings that come with the app. Plain curves, each one idea — the same seven Android has.
public enum EQTunings {
    private static func low(_ hz: Double, _ db: Double) -> EQFilter {
        EQFilter(shape: .lowShelf, hz: hz, gainDb: db, q: 0.7)
    }

    private static func high(_ hz: Double, _ db: Double) -> EQFilter {
        EQFilter(shape: .highShelf, hz: hz, gainDb: db, q: 0.7)
    }

    private static func peak(_ hz: Double, _ db: Double, _ q: Double) -> EQFilter {
        EQFilter(shape: .peak, hz: hz, gainDb: db, q: q)
    }

    private static func tuning(_ key: String, _ name: String, _ detail: String, _ filters: [EQFilter]) -> EQProfile {
        EQProfile(id: "tuning:" + key, name: name, detail: detail, filters: filters)
    }

    public static let flat = tuning("flat", "Flat", "The music as it was mastered", [])

    public static let all: [EQProfile] = [
        flat,
        tuning("bass", "Bass", "Weight underneath, nothing else moved", [low(120, 6)]),
        tuning("warm", "Warm", "A fuller body and a softer top", [low(180, 2.5), high(7_000, -3)]),
        tuning("vocal", "Vocal", "Voices brought forward",
               [low(90, -2), peak(350, -1.5, 1), peak(2_800, 3.5, 0.9), peak(8_000, 1, 1)]),
        tuning("bright", "Bright", "More air and detail", [peak(250, -1, 1), high(5_500, 4.5)]),
        tuning("loud", "Quiet room", "Bass and treble lifted, for listening low",
               [low(90, 5), peak(1_000, -2, 0.7), high(9_000, 4)]),
        tuning("soft", "Late night", "Easier on the ears",
               [low(80, -2.5), peak(3_200, -2.5, 1), high(9_000, -2)]),
    ]

    public static func profile(id: String) -> EQProfile? {
        all.first { $0.id == id }
    }
}
