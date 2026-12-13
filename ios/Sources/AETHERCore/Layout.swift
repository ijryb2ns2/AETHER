// Layout.swift — AETHERCore
// Now Playing layout decision, by AVAILABLE SIZE only — never by device model
// and never by a hard portrait/landscape flag (Phase 2b requirement).
// Pure Foundation, fully unit-testable. GPL-3.0 — AETHER.

import Foundation

public enum NowPlayingLayoutMode: String, Equatable, Sendable {
    /// Narrow: cover on top, controls below (VStack).
    case stacked
    /// Wide enough for columns: cover | controls | queue/lyrics (HStack).
    case columns
}

public enum NowPlayingLayout {
    /// Columns need width >= 700pt AND width > height (a size/aspect test, not an
    /// orientation flag): iPad landscape full-screen (1180x820) qualifies;
    /// iPad portrait (820x1180, 1024x1366) does not because width < height;
    /// split-view 1/2 and 2/3 in landscape (590x820, 787x820) also do not,
    /// so they stay stacked instead of clipping. Height >= 500 is a final guard.
    public static let columnsMinWidth: Double = 700
    public static let columnsMinHeight: Double = 500

    public static func mode(width: Double, height: Double) -> NowPlayingLayoutMode {
        (width >= columnsMinWidth && width > height && height >= columnsMinHeight) ? .columns : .stacked
    }

    /// Cover edge length for the stacked layout: fits width with 20pt edge padding
    /// on each side (Tokens.kt `Space.edge`), capped so controls always fit below.
    public static func stackedCoverSize(width: Double, height: Double) -> Double {
        let byWidth = width - 40
        let byHeight = height * 0.52
        return max(120, min(byWidth, byHeight))
    }

    /// Cover edge length for the columns layout: fits the left column.
    public static func columnsCoverSize(width: Double, height: Double) -> Double {
        let column = width * 0.38
        return max(160, min(column - 40, height - 120))
    }

    /// Whether the queue/lyrics column is shown (columns mode only).
    public static func showsSideColumn(width: Double, height: Double) -> Bool {
        mode(width: width, height: height) == .columns
    }
}

/// Home/Library layout: grid column count by available width.
/// 1 column < 500, 2 columns 500–899, 3 columns 900–1199, 4 columns >= 1200.
/// This is what makes split-view (narrow) and full-screen iPad (wide) both work.
public enum GridLayout {
    public static func columns(width: Double) -> Int {
        if width >= 1200 { return 4 }
        if width >= 900 { return 3 }
        if width >= 500 { return 2 }
        return 1
    }
}
