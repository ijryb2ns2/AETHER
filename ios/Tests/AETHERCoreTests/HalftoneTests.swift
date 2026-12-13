// HalftoneTests.swift — AETHERCoreTests

import XCTest
@testable import AETHERCore

final class HalftoneTests: XCTestCase {
    func testDotCountMatchesGrid() {
        // 100x100 at spacing 10 => 10x10 = 100 dots when all bright.
        let dots = Halftone.dots(width: 100, height: 100, spacing: 10) { _, _ in 1 }
        XCTAssertEqual(dots.count, 100)
    }
    func testBlackOmitsAllDots() {
        let dots = Halftone.dots(width: 100, height: 100, spacing: 10) { _, _ in 0 }
        XCTAssertTrue(dots.isEmpty)
    }
    func testToneIsClamped() {
        let dots = Halftone.dots(width: 20, height: 20, spacing: 10) { _, _ in 5 }
        XCTAssertTrue(dots.allSatisfy { $0.tone <= 1 })
    }
    func testZeroSpacingIsSafe() {
        XCTAssertTrue(Halftone.dots(width: 100, height: 100, spacing: 0) { _, _ in 1 }.isEmpty)
    }
    func testRadialBrightnessCentreIsBrightEdgeIsDark() {
        let b = Halftone.radialBrightness(cx: 50, cy: 50, radius: 50)
        XCTAssertGreaterThan(b(50, 50), b(0, 0))
    }
}
