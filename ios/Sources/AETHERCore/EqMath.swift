// EqMath.swift — AETHERCore
// RBJ cookbook biquads, ported from core/model Equaliser.kt (EqMath.coefficients).
// Pure Foundation. GPL-3.0 — AETHER. This is the one piece of Android audio
// maths carried over verbatim in behaviour; the DSP engine itself is NOT ported
// in the fake-data stage.

import Foundation

public enum EqShape: String, Sendable, CaseIterable, Codable {
    case peak, lowShelf, highShelf, lowPass, highPass
}

public struct EqFilter: Hashable, Equatable, Sendable, Codable {
    public let shape: EqShape
    public let hz: Double
    public let gainDb: Double
    public let q: Double
    public init(shape: EqShape, hz: Double, gainDb: Double = 0, q: Double = 0.707) {
        self.shape = shape; self.hz = hz; self.gainDb = gainDb; self.q = q
    }
}

public enum EqMath {
    /// Normalised biquad coefficients [b0, b1, b2, a1, a2] at sample rate `fs`.
    public static func coefficients(_ f: EqFilter, fs: Double) -> [Double] {
        let w = 2 * Double.pi * f.hz / fs
        let c = cos(w)
        let alpha = sin(w) / (2 * f.q)
        let a = pow(10.0, f.gainDb / 40.0)
        let shelf = 2 * sqrt(a) * alpha
        let raw: [Double]
        switch f.shape {
        case .peak:
            raw = [1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a]
        case .lowShelf:
            raw = [a * ((a + 1) - (a - 1) * c + shelf),
                   2 * a * ((a - 1) - (a + 1) * c),
                   a * ((a + 1) - (a - 1) * c - shelf),
                   (a + 1) + (a - 1) * c + shelf,
                   -2 * ((a - 1) + (a + 1) * c),
                   (a + 1) + (a - 1) * c - shelf]
        case .highShelf:
            raw = [a * ((a + 1) + (a - 1) * c + shelf),
                   -2 * a * ((a - 1) + (a + 1) * c),
                   a * ((a + 1) + (a - 1) * c - shelf),
                   (a + 1) - (a - 1) * c + shelf,
                   2 * ((a - 1) - (a + 1) * c),
                   (a + 1) - (a - 1) * c - shelf]
        case .lowPass:
            raw = [(1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha]
        case .highPass:
            raw = [(1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha]
        }
        let a0 = raw[3]
        return [raw[0] / a0, raw[1] / a0, raw[2] / a0, raw[4] / a0, raw[5] / a0]
    }

    /// One biquad's gain at `hz`, in dB.
    public static func responseDb(_ c: [Double], hz: Double, fs: Double) -> Double {
        let w = 2 * Double.pi * hz / fs
        let cw = cos(w), sw = sin(w), c2w = cos(2 * w), s2w = sin(2 * w)
        let numRe = c[0] + c[1] * cw + c[2] * c2w
        let numIm = c[1] * sw + c[2] * s2w
        let denRe = 1 + c[3] * cw + c[4] * c2w
        let denIm = c[3] * sw + c[4] * s2w
        let ratio = (numRe * numRe + numIm * numIm) / (denRe * denRe + denIm * denIm)
        return 10 * log10(max(ratio, 1e-12))
    }

    /// A flat (0 dB) filter must measure 0 dB everywhere — the port's invariant.
    public static func isFlat(_ f: EqFilter, fs: Double = 48_000) -> Bool {
        let c = coefficients(f, fs: fs)
        return abs(responseDb(c, hz: 1000, fs: fs)) < 0.01
    }
}
