// Ink.swift — AETHER (iOS)
// Colours from core/designsystem Tokens.kt `Ink`. Pure black is the room.
// GPL-3.0 — AETHER (GHOSTxASR/AETHER).

import SwiftUI

enum Ink {
    static let black = Color(red: 0, green: 0, blue: 0)
    static let white = Color.white
    static let grey = Color(red: 0x9A / 255, green: 0x9A / 255, blue: 0x9A / 255)
    static let dim = Color(red: 0x5E / 255, green: 0x5E / 255, blue: 0x5E / 255)
    static let faint = Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3A / 255)
    static let charcoal = Color(red: 0x0D / 255, green: 0x0D / 255, blue: 0x0D / 255)
    static let coal = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x16 / 255)
    static let hairline = Color.white.opacity(0x1A / 255)
    static let edge = Color.white.opacity(0x33 / 255)
    /// The one colour AETHER owns: the dial's hand, and nothing else.
    static let signal = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)

    /// 4pt grid, edge 20pt everywhere (Tokens.kt `Space`).
    static let edgePadding: CGFloat = 20
}
