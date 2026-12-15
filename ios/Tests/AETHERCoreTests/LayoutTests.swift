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
        XCTAssertLessThanOrEqual(artHeight, 820 - NowPlayingLayout.columnsChromeHeight)
    }
    func testWideLayoutUsesPortraitArtworkAndEqualPlayerWidth() {
        let width = 1180.0, height = 820.0
        XCTAssertTrue(NowPlayingLayout.showsSideColumn(width: width, height: height))
        let column = NowPlayingLayout.columnsMainColumnWidth(width: width, sideColumn: true)
        let artWidth = NowPlayingLayout.columnsArtworkWidth(width: width, sideColumn: true)
        let artHeight = NowPlayingLayout.columnsArtworkHeight(width: width, height: height, sideColumn: true)
        XCTAssertEqual(artWidth, column - 16, accuracy: 0.001)
        XCTAssertEqual(artHeight, min(artWidth * 1.5, height - NowPlayingLayout.columnsChromeHeight), accuracy: 0.001)
        XCTAssertGreaterThan(artHeight, artWidth)
    }
    func testMediumLandscapeHidesSidebarInsteadOfSqueezingPlayer() {
        let width = 1024.0, height = 768.0
        XCTAssertFalse(NowPlayingLayout.showsSideColumn(width: width, height: height))
        let column = NowPlayingLayout.columnsMainColumnWidth(width: width, sideColumn: false)
        let artWidth = NowPlayingLayout.columnsArtworkWidth(width: width, sideColumn: false)
        let artHeight = NowPlayingLayout.columnsArtworkHeight(width: width, height: height, sideColumn: false)
        XCTAssertEqual(artWidth, column - 16, accuracy: 0.001)
        XCTAssertEqual(artHeight, height - NowPlayingLayout.columnsChromeHeight, accuracy: 0.001)
        XCTAssertGreaterThan(artHeight, artWidth)
    }
    /// The cover and everything under it have to fit the window, or the album line and any message
    /// are pushed off the bottom — which is what the listener saw at tall iPad sizes.
    func testTheCoverAndItsChromeFitTheWindow() {
        for (width, height) in [(1180.0, 820.0), (1194.0, 834.0), (1366.0, 1024.0), (1568.0, 1076.0)] {
            let side = NowPlayingLayout.showsSideColumn(width: width, height: height)
            let art = NowPlayingLayout.columnsArtworkHeight(width: width, height: height, sideColumn: side)
            XCTAssertLessThanOrEqual(art + NowPlayingLayout.columnsChromeHeight, height,
                                     "\(Int(width))x\(Int(height)) leaves the last lines nowhere to go")
        }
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

    // iPhone + iPad interface: same content-width rules drive both devices.
    func testAlbumColumnsOnPhoneAndPad() {
        XCTAssertEqual(GridLayout.albumColumns(width: 280), 1)   // iPhone SE content
        XCTAssertEqual(GridLayout.albumColumns(width: 353), 2)   // iPhone 15 content
        XCTAssertEqual(GridLayout.albumColumns(width: 410), 2)   // iPhone Pro Max content
        XCTAssertEqual(GridLayout.albumColumns(width: 460), 2)   // iPad portrait, sidebar shown
        XCTAssertEqual(GridLayout.albumColumns(width: 664), 3)   // 12.9" iPad portrait, sidebar shown
        XCTAssertEqual(GridLayout.albumColumns(width: 780), 3)   // iPad portrait, full width
        XCTAssertEqual(GridLayout.albumColumns(width: 820), 3)   // iPad landscape, sidebar shown
        XCTAssertEqual(GridLayout.albumColumns(width: 1140), 4)  // 11" iPad landscape, full width
        XCTAssertEqual(GridLayout.albumColumns(width: 1326), 4)  // 12.9" iPad landscape, full width
    }
    func testLibraryColumnsOnPhoneAndPad() {
        XCTAssertEqual(GridLayout.libraryColumns(width: 353), 1)
        XCTAssertEqual(GridLayout.libraryColumns(width: 460), 1)
        XCTAssertEqual(GridLayout.libraryColumns(width: 664), 2)
        XCTAssertEqual(GridLayout.libraryColumns(width: 780), 2)
    }
    func testShellChromeFollowsAvailableWidth() {
        XCTAssertEqual(ShellLayout.chrome(compactWidth: true), .bottomTabBar)   // iPhone, Slide Over
        XCTAssertEqual(ShellLayout.chrome(compactWidth: false), .sidebar)       // iPad full screen
    }
    func testStackedMetricsCompactOnPhoneRoomierOnPad() {
        // iPhone 15 portrait: compact tuning so the whole instrument fits one screen.
        let phone = NowPlayingLayout.stackedMetrics(width: 393)
        XCTAssertTrue(phone.compact)
        XCTAssertEqual(phone.spacing, 8, accuracy: 0.001)
        XCTAssertLessThan(phone.dialHeight, 180)
        XCTAssertLessThan(phone.coverHeightFraction, 0.52)
        // iPad portrait: the original roomier stacked layout, unchanged.
        let pad = NowPlayingLayout.stackedMetrics(width: 820)
        XCTAssertFalse(pad.compact)
        XCTAssertEqual(pad.spacing, 16, accuracy: 0.001)
        XCTAssertEqual(pad.dialHeight, 180, accuracy: 0.001)
        XCTAssertEqual(pad.coverHeightFraction, 0.52, accuracy: 0.001)
        // Phone cover fits the width with the 20pt edge padding on both sides.
        let cover = NowPlayingLayout.stackedCoverSize(width: 393, height: 852)
        XCTAssertGreaterThan(cover, 120)
        XCTAssertLessThanOrEqual(cover, 393 - 40)
    }
}
