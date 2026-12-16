// EqualiserTests.swift — AETHERCoreTests
// GPL-3.0 — AETHER.

import XCTest
@testable import AETHERCore

final class EqualiserTests: XCTestCase {
    private func response(_ filters: [EQFilter], at hz: Double) -> Double {
        filters.map { EQMath.responseDb(EQMath.coefficients($0), hz: hz) }.reduce(0, +)
    }

    func testAFlatPeakChangesNothing() {
        let filter = EQFilter(shape: .peak, hz: 1_000, gainDb: 0, q: 1)
        let c = EQMath.coefficients(filter)
        // Normalised, a 0 dB bell has the same numerator and denominator — which is what
        // "changes nothing" means; the coefficients are not the identity, the response is.
        XCTAssertEqual(c[0], 1, accuracy: 1e-12)
        XCTAssertEqual(c[1], c[3], accuracy: 1e-12)
        XCTAssertEqual(c[2], c[4], accuracy: 1e-12)
        for hz in [20.0, 100, 1_000, 10_000, 19_000] {
            XCTAssertEqual(EQMath.responseDb(c, hz: hz), 0, accuracy: 1e-9, "\(hz) Hz")
        }
    }

    func testALowShelfLiftsTheBottomAndLeavesTheTop() {
        let shelf = [EQFilter(shape: .lowShelf, hz: 120, gainDb: 6, q: 0.7)]
        XCTAssertEqual(response(shelf, at: 20), 6, accuracy: 0.5)
        XCTAssertEqual(response(shelf, at: 10_000), 0, accuracy: 0.1)
    }

    func testAHighShelfLiftsTheTopAndLeavesTheBottom() {
        let shelf = [EQFilter(shape: .highShelf, hz: 5_500, gainDb: 4.5, q: 0.7)]
        XCTAssertEqual(response(shelf, at: 16_000), 4.5, accuracy: 0.6)
        XCTAssertEqual(response(shelf, at: 60), 0, accuracy: 0.2)
    }

    func testAPeakIsItsGainAtItsCentreAndNothingFarAway() {
        let bell = [EQFilter(shape: .peak, hz: 2_800, gainDb: 3.5, q: 0.9)]
        XCTAssertEqual(response(bell, at: 2_800), 3.5, accuracy: 0.15)
        XCTAssertEqual(response(bell, at: 100), 0, accuracy: 1)
    }

    func testALowPassCutsWhatIsAboveIt() {
        let pass = [EQFilter(shape: .lowPass, hz: 8_000, q: 0.707)]
        XCTAssertEqual(response(pass, at: 100), 0, accuracy: 0.05)
        XCTAssertLessThan(response(pass, at: 16_000), -6)
        XCTAssertEqual(response(pass, at: 8_000), -3, accuracy: 0.6)
    }

    func testCascadedBiquadsAddUp() {
        let a = EQFilter(shape: .peak, hz: 500, gainDb: 3, q: 1)
        let b = EQFilter(shape: .highShelf, hz: 6_000, gainDb: -2, q: 0.7)
        let together = [a, b]
        for hz in [50.0, 500, 3_000, 12_000] {
            let expected = EQMath.responseDb(EQMath.coefficients(a), hz: hz)
                + EQMath.responseDb(EQMath.coefficients(b), hz: hz)
            XCTAssertEqual(response(together, at: hz), expected, accuracy: 1e-9)
        }
    }

    func testTheHighestGainIsWhatABoostHasToAnswerFor() {
        let bass = EQTunings.profile(id: "tuning:bass")!
        XCTAssertEqual(EQMath.peakDb(bass.filters), 6, accuracy: 0.3)
        XCTAssertEqual(EQMath.peakDb(EQTunings.flat.filters), 0, accuracy: 1e-9)
    }

    func testTheDrawnCurveHasTheShapeTheFiltersDo() {
        let vocal = EQTunings.profile(id: "tuning:vocal")!
        let curve = EQMath.curve(vocal.filters, points: 96)
        XCTAssertEqual(curve.count, 96)
        XCTAssertEqual(curve.max()!, EQMath.peakDb(vocal.filters), accuracy: 0.4)
        XCTAssertTrue(curve.allSatisfy { $0.isFinite })
    }

    func testQBecomesAWidthInOctaves() {
        XCTAssertEqual(EQMath.bandwidthOctaves(q: 0.707), 1.9, accuracy: 0.1)
        XCTAssertGreaterThan(EQMath.bandwidthOctaves(q: 0.5), EQMath.bandwidthOctaves(q: 2))
        XCTAssertTrue(EQMath.bandwidthOctaves(q: 0).isFinite)
    }

    func testTheTuningsAreTheSevenAndroidHas() {
        XCTAssertEqual(EQTunings.all.map(\.name),
                       ["Flat", "Bass", "Warm", "Vocal", "Bright", "Quiet room", "Late night"])
        XCTAssertEqual(Set(EQTunings.all.map(\.id)).count, EQTunings.all.count)
        XCTAssertFalse(EQTunings.flat.shaping)
        for profile in EQTunings.all where profile.id != EQTunings.flat.id {
            XCTAssertTrue(profile.shaping, profile.name)
            XCTAssertFalse(profile.detail?.isEmpty ?? true, profile.name)
        }
    }

    func testWhereAFrequencySitsAlongTheDrawnWidth() {
        XCTAssertEqual(EQMath.across(hz: 20), 0, accuracy: 1e-9)
        XCTAssertEqual(EQMath.across(hz: 20_000), 1, accuracy: 1e-9)
        XCTAssertEqual(EQMath.across(hz: 632), 0.5, accuracy: 0.01)
    }
}
