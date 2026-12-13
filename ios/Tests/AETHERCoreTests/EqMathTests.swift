// EqMathTests.swift — AETHERCoreTests
// Port invariant from Equaliser.kt: a flat filter measures 0 dB.

import XCTest
@testable import AETHERCore

final class EqMathTests: XCTestCase {
    func testFlatPeakIsZeroDb() {
        let f = EqFilter(shape: .peak, hz: 1000, gainDb: 0, q: 1)
        XCTAssertTrue(EqMath.isFlat(f))
    }
    func testBoostPeakMeasuresBoostAtCentre() {
        let f = EqFilter(shape: .peak, hz: 1000, gainDb: 6, q: 1)
        let c = EqMath.coefficients(f, fs: 48_000)
        let db = EqMath.responseDb(c, hz: 1000, fs: 48_000)
        XCTAssertEqual(db, 6, accuracy: 0.5)
    }
    func testCoefficientsCount() {
        let f = EqFilter(shape: .lowShelf, hz: 120, gainDb: 6, q: 0.7)
        XCTAssertEqual(EqMath.coefficients(f, fs: 48_000).count, 5)
    }
    func testLowPassAttenuatesHighs() {
        let f = EqFilter(shape: .lowPass, hz: 1000, gainDb: 0, q: 0.707)
        let c = EqMath.coefficients(f, fs: 48_000)
        XCTAssertLessThan(EqMath.responseDb(c, hz: 10_000, fs: 48_000), -10)
    }
}
