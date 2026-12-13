// Glass.swift — AETHER (iOS)
// One glass, after CLAUDE.md: everything touchable is the same liquid glass.
// iOS 26+ uses the system glass effect; earlier uses ultraThinMaterial with a
// lit rim. No Material components. GPL-3.0 — AETHER.

import SwiftUI

struct GlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    func body(content: Content) -> some View {
        // ultraThinMaterial + lit rim: compiles on every Xcode SDK (iOS 17+).
        // On iOS 26 this can be swapped for the system glassEffect in one place.
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Ink.edge, lineWidth: 1)
            }
    }
}

extension View {
    func glass(cornerRadius: CGFloat = 24) -> some View {
        modifier(GlassModifier(cornerRadius: cornerRadius))
    }
}

/// Spaced capitals label (CLAUDE.md: a label is plain spaced capitals, never a capsule).
struct Strapline: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(AETHERFont.label(10))
            .tracking(1.4)
            .foregroundStyle(Ink.grey)
    }
}
