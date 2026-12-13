// HalftoneView.swift — AETHER (iOS)
// Static halftone backdrop from AETHERCore.Halftone geometry.
// The Android DotMorph animates between prints; this stage draws one print.
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct HalftoneView: View {
    var spacing: CGFloat = 7
    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width), h = Double(geo.size.height)
            let brightness = Halftone.radialBrightness(cx: w / 2, cy: h * 0.38, radius: max(w, h) * 0.55)
            let dots = Halftone.dots(width: w, height: h, spacing: Double(spacing), brightness: brightness)
            Canvas { ctx, _ in
                for d in dots {
                    let r = CGFloat(d.tone) * spacing * 0.42
                    let rect = CGRect(x: d.x - Double(r), y: d.y - Double(r),
                                      width: Double(r * 2), height: Double(r * 2))
                    ctx.fill(Circle().path(in: rect), with: .color(.white.opacity(0.85)))
                }
            }
        }
    }
}

/// A statue image treated as a print: black-and-white, halftone dots over black.
struct StatuePrint: View {
    let asset: String
    var body: some View {
        ZStack {
            Ink.black
            if let img = UIImage(named: asset) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .grayscale(1)
                    .opacity(0.55)
                    .clipped()
            }
            HalftoneView(spacing: 6)
                .opacity(0.5)
        }
    }
}
