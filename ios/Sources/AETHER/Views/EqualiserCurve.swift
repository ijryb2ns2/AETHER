// EqualiserCurve.swift — AETHER (iOS)
// The tuning drawn: the same filters the engine is given, summed by AETHERCore's arithmetic,
// across 20 Hz to 20 kHz, ±12 dB either side of the flat line.
// GPL-3.0 — AETHER.

import SwiftUI

struct EqualiserCurve: View {
    let filters: [EQFilter]

    /// How far either side of nothing changed the drawing goes, in dB.
    private static let range = 12.0

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2
            var flat = Path()
            flat.move(to: CGPoint(x: 0, y: middle))
            flat.addLine(to: CGPoint(x: size.width, y: middle))
            context.stroke(flat, with: .color(Ink.hairline), lineWidth: 1)

            let points = EQMath.curve(filters, points: 96)
            guard points.count > 1 else { return }
            var curve = Path()
            for (index, db) in points.enumerated() {
                let x = size.width * Double(index) / Double(points.count - 1)
                let clamped = min(max(db, -Self.range), Self.range)
                let y = middle - CGFloat(clamped / Self.range) * (size.height / 2 - 4)
                if index == 0 {
                    curve.move(to: CGPoint(x: x, y: y))
                } else {
                    curve.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(curve, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
        .accessibilityLabel("Equaliser curve")
    }
}
