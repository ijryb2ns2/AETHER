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

    /// Stacked Now Playing tuning by available width (never by device model):
    /// compact widths (iPhone, iPhone-sized Slide Over — under 500pt) fit the
    /// whole instrument on one screen: a smaller print, a shorter dial and
    /// tighter spacing. Regular widths (iPad portrait) keep the larger print
    /// that grows into the lower space.
    public struct StackedMetrics: Equatable, Sendable {
        public let compact: Bool
        public let spacing: Double
        public let verticalPadding: Double
        public let dialHeight: Double
        public let coverHeightFraction: Double
        public let titleSize: Double
    }

    public static let compactStackedMaxWidth: Double = 500

    public static func stackedMetrics(width: Double) -> StackedMetrics {
        if width < compactStackedMaxWidth {
            return StackedMetrics(compact: true, spacing: 8, verticalPadding: 8,
                                  dialHeight: 112, coverHeightFraction: 0.34, titleSize: 24)
        }
        return StackedMetrics(compact: false, spacing: 16, verticalPadding: 16,
                              dialHeight: 180, coverHeightFraction: 0.52, titleSize: 28)
    }

    /// Cover edge length for the stacked layout: fits width with 20pt edge padding
    /// on each side (Tokens.kt `Space.edge`), capped so controls always fit below.
    public static func stackedCoverSize(width: Double, height: Double) -> Double {
        let fraction = stackedMetrics(width: width).coverHeightFraction
        let byWidth = width - 40
        let byHeight = height * fraction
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

    /// The chrome around the artwork: header (~44), the two 16pt gaps, a two-line title with its
    /// artist and album lines (~102), room for one message line (~16) and the 32pt of vertical
    /// padding. `220` was under that, so at tall sizes the album line and any message were pushed
    /// off the bottom — the "some albums are covered" the listener saw.
    public static let columnsChromeHeight: Double = 250

    public static func columnsArtworkHeight(width: Double, height: Double, sideColumn: Bool) -> Double {
        let artWidth = columnsArtworkWidth(width: width, sideColumn: sideColumn)
        let availableHeight = max(120, height - columnsChromeHeight)
        return min(artWidth * 1.5, availableHeight)
    }
}

/// Home/Library layout: grid column count by available width.
/// 1 column < 500, 2 columns 500–899, 3 columns 900–1199, 4 columns >= 1200.
/// This is what makes split-view (narrow) and full-screen iPad (wide) both work.
/// `columns` is the original size rule, kept unchanged; the Listen and Library
/// screens use `albumColumns` / `libraryColumns` (content-width rules shared by
/// iPhone and iPad).
public enum GridLayout {
    public static func columns(width: Double) -> Int {
        if width >= 1200 { return 4 }
        if width >= 900 { return 3 }
        if width >= 500 { return 2 }
        return 1
    }

    /// Album covers on Listen: `width` is the CONTENT width (screen width minus
    /// the 20pt edge padding on both sides). iPhone (353pt content) gets two
    /// columns; iPhone SE (280pt) one; iPad with the sidebar (460pt) two;
    /// 12.9" iPad portrait with the sidebar (664pt) three; iPad portrait at full
    /// width (780pt) three; 12.9" iPad landscape at full width (1326pt) four.
    /// Decided by available width only, like NowPlayingLayout.
    public static func albumColumns(width: Double) -> Int {
        if width >= 1100 { return 4 }
        if width >= 640 { return 3 }
        if width >= 320 { return 2 }
        return 1
    }

    /// Library rows: one column on iPhone, two once the content width can give
    /// each row a comfortable line (iPad portrait / landscape, wide split view).
    public static func libraryColumns(width: Double) -> Int {
        width >= 640 ? 2 : 1
    }
}

/// Shell chrome decision. iPhone and narrow iPad windows (compact size class)
/// use the bottom glass tab bar, like Android's rooms. Full-size iPad keeps the
/// sidebar. This mirrors SwiftUI's own available-width size class, so split
/// view and Slide Over fall back to the tab bar instead of squeezing a sidebar.
public enum ShellLayout {
    public enum Chrome: String, Equatable, Sendable {
        /// Compact width: bottom glass tab bar, no sidebar toggle in headers.
        case bottomTabBar
        /// Regular width: sidebar + detail, headers carry the sidebar toggle.
        case sidebar
    }

    public static func chrome(compactWidth: Bool) -> Chrome {
        compactWidth ? .bottomTabBar : .sidebar
    }
}
