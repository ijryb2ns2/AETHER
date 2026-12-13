// ClockDial.swift — AETHER (iOS)
// The dial in place of a progress bar (README): an arc of fine marks and a red
// needle you take in your hand. After core/designsystem ClockDial.kt's idea.
// Fake-data stage: progress is driven by FakePlayer's timer. GPL-3.0 — AETHER.

import Foundation
import SwiftUI

struct ClockDial: View {
    /// 0...1
    var progress: Double
    var onSeek: (Double) -> Void = { _ in }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size / 2 - 8
            Canvas { ctx, _ in
                // Arc of fine marks: 270 degrees, from -225deg to 45deg.
                let start = -225.0, sweep = 270.0
                for i in 0...60 {
                    let a = (start + sweep * Double(i) / 60) * Double.pi / 180
                    let isMajor = i % 10 == 0
                    let r1 = radius - (isMajor ? 10 : 5)
                    let p1 = CGPoint(x: center.x + CGFloat(cos(a)) * r1,
                                     y: center.y + CGFloat(sin(a)) * r1)
                    let p2 = CGPoint(x: center.x + CGFloat(cos(a)) * radius,
                                     y: center.y + CGFloat(sin(a)) * radius)
                    var path = Path(); path.move(to: p1); path.addLine(to: p2)
                    ctx.stroke(path, with: .color(.white.opacity(isMajor ? 0.7 : 0.3)),
                               lineWidth: isMajor ? 1.2 : 0.6)
                }
                // Progress arc.
                let endA = (start + sweep * progress) * Double.pi / 180
                var arc = Path()
                arc.addArc(center: center, radius: radius - 16,
                           startAngle: .degrees(start), endAngle: .degrees(start + sweep * progress),
                           clockwise: false)
                ctx.stroke(arc, with: .color(.white.opacity(0.9)), lineWidth: 2)
                _ = endA
                // Red needle.
                let na = (start + sweep * progress) * Double.pi / 180
                let tip = CGPoint(x: center.x + CGFloat(cos(na)) * (radius - 16),
                                  y: center.y + CGFloat(sin(na)) * (radius - 16))
                var needle = Path(); needle.move(to: center); needle.addLine(to: tip)
                ctx.stroke(needle, with: .color(Ink.signal), lineWidth: 2.5)
                ctx.fill(Circle().path(in: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)),
                         with: .color(Ink.signal))
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let v = value.location
                        let dx = Double(v.x - center.x), dy = Double(v.y - center.y)
                        var deg = atan2(dy, dx) * 180 / Double.pi
                        if deg < 0 { deg += 360 }
                        // Map angle (0deg = east) onto the 270deg sweep starting at -225deg (=135deg).
                        var rel = deg - 135
                        if rel < 0 { rel += 360 }
                        if rel > 270 { rel = rel < 315 ? 270 : 0 }
                        onSeek(min(1, max(0, rel / 270)))
                    }
            )
        }
    }
}
