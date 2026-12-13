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
    /// so they stay stacked instead of clipping. Height >= 600 is a final guard.
    public static let columnsMinWidth: Double = 700
    public static let columnsMinHeight: Double = 600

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

    /// Keep a queue/lyrics sidebar only when there is enough width for it without
    /// squeezing the cover and player controls. Medium landscape windows use two
    /// equal main columns instead.
    public static let sideColumnMinWidth: Double = 1100
    public static let sideColumnWidth: Double = 280
    public static let columnsGap: Double = 24

    public static func showsSideColumn(width: Double, height: Double) -> Bool {
        mode(width: width, height: height) == .columns && width >= sideColumnMinWidth
    }

    /// Equal widths for album art and playback controls, calculated from the
    /// actual available width (not the device model).
    public static func columnsMainColumnWidth(width: Double, sideColumn: Bool) -> Double {
        let side = sideColumn ? sideColumnWidth : 0
        return max(0, (width - 40 - 2 * columnsGap - side) / 2)
    }

    /// Album art uses its source 2:3 portrait aspect instead of being cropped to
    /// a square, using the landscape window's otherwise-empty lower space.
    public static func columnsArtworkWidth(width: Double, sideColumn: Bool) -> Double {
        max(120, columnsMainColumnWidth(width: width, sideColumn: sideColumn) - 16)
    }

    public static func columnsArtworkHeight(width: Double, height: Double, sideColumn: Bool) -> Double {
        let artWidth = columnsArtworkWidth(width: width, sideColumn: sideColumn)
        let availableHeight = max(120, height - 220)
        return min(artWidth * 1.5, availableHeight)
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
