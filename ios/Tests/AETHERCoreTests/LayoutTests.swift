// LayoutTests.swift — AETHERCoreTests
// Phase 2b acceptance: layout by available size, not device/orientation.
// Run on macOS/Linux: `swift test` (Package.swift) or Xcode Test.

import XCTest
@testable import AETHERCore

final class LayoutTests: XCTestCase {
    func testPortraitIPadIsStacked() {
        // iPad portrait full-screen: 820 x 1180
        XCTAssertEqual(NowPlayingLayout.mode(width: 820, height: 1180), .stacked)
    }
    func testLandscapeIPadIsColumns() {
        // iPad landscape full-screen: 1180 x 820
        XCTAssertEqual(NowPlayingLayout.mode(width: 1180, height: 820), .columns)
    }
    func testSplitViewHalfIsStacked() {
        // Split-view 1/2 landscape: ~590 x 820 — must NOT clip into columns.
        XCTAssertEqual(NowPlayingLayout.mode(width: 590, height: 820), .stacked)
    }
    func testSplitViewTwoThirdsIsStacked() {
        // Split-view 2/3 landscape: ~787 x 820 — width < height, so stacked.
        // Columns here would clip (cover + controls + 300pt side column > 787pt).
        XCTAssertEqual(NowPlayingLayout.mode(width: 787, height: 820), .stacked)
    }
    func testLargePortraitIsStacked() {
        // 12.9" portrait: 1024 x 1366 — width < height, so stacked.
        XCTAssertEqual(NowPlayingLayout.mode(width: 1024, height: 1366), .stacked)
    }
    func testNarrowHeightStacksEvenIfWide() {
        XCTAssertEqual(NowPlayingLayout.mode(width: 1200, height: 400), .stacked)
        XCTAssertEqual(NowPlayingLayout.mode(width: 1000, height: 550), .stacked)
    }
    func testCoverSizesArePositiveAndFit() {
        let s = NowPlayingLayout.stackedCoverSize(width: 820, height: 1180)
        XCTAssertGreaterThan(s, 120)
        XCTAssertLessThanOrEqual(s, 820 - 40)
        let artWidth = NowPlayingLayout.columnsArtworkWidth(width: 1180, sideColumn: true)
        let artHeight = NowPlayingLayout.columnsArtworkHeight(width: 1180, height: 820, sideColumn: true)
        XCTAssertGreaterThan(artWidth, 160)
        XCTAssertGreaterThan(artHeight, artWidth)
        XCTAssertLessThanOrEqual(artHeight, 820 - 220)
    }
    func testWideLayoutUsesPortraitArtworkAndEqualPlayerWidth() {
        let width = 1180.0, height = 820.0
        XCTAssertTrue(NowPlayingLayout.showsSideColumn(width: width, height: height))
        let column = NowPlayingLayout.columnsMainColumnWidth(width: width, sideColumn: true)
        let artWidth = NowPlayingLayout.columnsArtworkWidth(width: width, sideColumn: true)
        let artHeight = NowPlayingLayout.columnsArtworkHeight(width: width, height: height, sideColumn: true)
        XCTAssertEqual(artWidth, column - 16, accuracy: 0.001)
        XCTAssertEqual(artHeight, min(artWidth * 1.5, height - 220), accuracy: 0.001)
        XCTAssertGreaterThan(artHeight, artWidth)
    }
    func testMediumLandscapeHidesSidebarInsteadOfSqueezingPlayer() {
        let width = 1024.0, height = 768.0
        XCTAssertFalse(NowPlayingLayout.showsSideColumn(width: width, height: height))
        let column = NowPlayingLayout.columnsMainColumnWidth(width: width, sideColumn: false)
        let artWidth = NowPlayingLayout.columnsArtworkWidth(width: width, sideColumn: false)
        let artHeight = NowPlayingLayout.columnsArtworkHeight(width: width, height: height, sideColumn: false)
        XCTAssertEqual(artWidth, column - 16, accuracy: 0.001)
        XCTAssertEqual(artHeight, height - 220, accuracy: 0.001)
        XCTAssertGreaterThan(artHeight, artWidth)
    }
    func testQueueSidebarThresholdAndCollapseSpace() {
        XCTAssertTrue(NowPlayingLayout.showsSideColumn(width: 1180, height: 820))
        XCTAssertFalse(NowPlayingLayout.showsSideColumn(width: 1024, height: 768))
        let withQueue = NowPlayingLayout.columnsMainColumnWidth(width: 1180, sideColumn: true)
        let collapsed = NowPlayingLayout.columnsMainColumnWidth(width: 1180, sideColumn: false)
        XCTAssertGreaterThan(collapsed, withQueue)
    }
    func testGridColumns() {
        XCTAssertEqual(GridLayout.columns(width: 400), 1)
        XCTAssertEqual(GridLayout.columns(width: 600), 2)
        XCTAssertEqual(GridLayout.columns(width: 1000), 3)
        XCTAssertEqual(GridLayout.columns(width: 1366), 4)
    }
}
