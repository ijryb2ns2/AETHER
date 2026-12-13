// Halftone.swift — AETHERCore
// Halftone dot grid generation, after core/designsystem DotMorph.kt's lattice idea
// (dots ranked by brightness; radius from tone). The Android version animates a
// mesh between two prints with AGSL; the iOS fake-data stage draws a static grid
// with SwiftUI Canvas. This file is the pure geometry, unit-testable.
// GPL-3.0 — AETHER.

import Foundation

public struct HalftoneDot: Hashable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    /// 0...1 — dot radius as a fraction of half the spacing.
    public let tone: Double
    public init(x: Double, y: Double, tone: Double) { self.x = x; self.y = y; self.tone = tone }
}

public enum Halftone {
    /// Dots on a regular lattice covering `width` x `height`, `spacing` apart.
    /// `brightness(x, y)` returns 0...1 (0 = black, 1 = white); brighter = larger dot.
    /// Dots with tone <= 0.02 are omitted (pure black stays pure black).
    public static func dots(
        width: Double, height: Double, spacing: Double,
        brightness: (Double, Double) -> Double
    ) -> [HalftoneDot] {
        guard spacing > 0, width > 0, height > 0 else { return [] }
        var out: [HalftoneDot] = []
        var y = spacing / 2
        while y < height {
            var x = spacing / 2
            while x < width {
                let b = min(1, max(0, brightness(x, y)))
                if b > 0.02 { out.append(HalftoneDot(x: x, y: y, tone: b)) }
                x += spacing
            }
            y += spacing
        }
        return out
    }

    /// A simple radial brightness used for the fake statue backdrop:
    /// bright in the middle, fading to black at the edges.
    public static func radialBrightness(cx: Double, cy: Double, radius: Double) -> (Double, Double) -> Double {
        { x, y in
            let dx = (x - cx) / max(radius, 1)
            let dy = (y - cy) / max(radius, 1)
            let d = sqrt(dx * dx + dy * dy)
            return min(1, max(0, 1 - d))
        }
    }
}
