// EqTextTests.swift — AETHERCoreTests
// The equaliser profile readers against the shapes AutoEq, squig.link, Equalizer APO, Peace and
// Wavelet write (Android EqText tests' cases), plus the shipped headphones file.

import XCTest
@testable import AETHERCore

final class EqTextTests: XCTestCase {
    func testAParametricLineGivesOnePeak() throws {
        let filters = try XCTUnwrap(EqText.parse("Filter 1: ON PK Fc 105 Hz Gain -3 dB Q 0.7"))
        XCTAssertEqual(filters.count, 1)
        XCTAssertEqual(filters[0].shape, .peak)
        XCTAssertEqual(filters[0].hz, 105, accuracy: 0.001)
        XCTAssertEqual(filters[0].gainDb, -3, accuracy: 0.001)
        XCTAssertEqual(filters[0].q, 0.7, accuracy: 0.001)
    }

    func testEveryShapeNameAndSwitchAreRead() throws {
        let text = """
        Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
        Filter 2: ON HSC Fc 10 kHz Gain -2 dB Q 0.70
        Filter 3: ON LPQ Fc 15 kHz Q 0.71
        Filter 4: ON HP Fc 30 Hz
        Filter 5: OFF PK Fc 1 kHz Gain 3 dB Q 1.0
        Filter 6: ON PK Fc 1,5 kHz Gain 2,5 dB Q 2
        """
        let filters = try XCTUnwrap(EqText.parse(text))
        XCTAssertEqual(filters.count, 5)
        XCTAssertEqual(filters.map(\.shape), [.lowShelf, .highShelf, .lowPass, .highPass, .peak])
        XCTAssertEqual(filters[1].hz, 10_000, accuracy: 0.001)
        XCTAssertEqual(filters[3].gainDb, 0, accuracy: 0.001)
        XCTAssertEqual(filters[4].hz, 1_500, accuracy: 0.001)
        XCTAssertEqual(filters[4].gainDb, 2.5, accuracy: 0.001)
    }

    func testNumbersAreKeptWithinWhatAFilterCanDo() throws {
        let filters = try XCTUnwrap(EqText.parse("Filter 1: ON PK Fc 1 Hz Gain 90 dB Q 100"))
        XCTAssertEqual(filters[0].hz, 10, accuracy: 0.001)
        XCTAssertEqual(filters[0].gainDb, 24, accuracy: 0.001)
        XCTAssertEqual(filters[0].q, 30, accuracy: 0.001)
    }

    func testAGraphicCurveBecomesTwentyPeaksThatSitOnIt() throws {
        let filters = try XCTUnwrap(EqText.parse("GraphicEQ: 20 -1; 50 0.5; 100 2; 500 1; 1000 0; 4000 -1.5; 10000 -3"))
        XCTAssertEqual(filters.count, 20)
        XCTAssertTrue(filters.allSatisfy { $0.shape == .peak && $0.q == 2 })
        // Flat at 1 kHz: the fitted peaks sit on the curve within a decibel and a half.
        let db = EqMathCurve.curve(filters, points: 256)
        XCTAssertLessThan(abs(db[128]), 1.5)
    }

    func testNonsenseIsNotAProfileAndNeverThrows() {
        XCTAssertNil(EqText.parse(""))
        XCTAssertNil(EqText.parse("hello world"))
        XCTAssertNil(EqText.parse("GraphicEQ: 20 -1"))
        XCTAssertNil(EqText.parse("Filter 1: ON XY Fc 100 Hz"))
        XCTAssertNil(EqText.parse("Filter 1: ON PK Gain 3 dB"))
    }

    func testTheShippedHeadphonesFileHasItsProfiles() throws {
        // The profiles ship with the core target, not the test bundle: read them from the source tree.
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AETHERCore/Resources/eq_headphones.json")
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(YTJson.parse(data))
        let profiles = EqText.parseHeadphones(json)
        XCTAssertGreaterThanOrEqual(profiles.count, 30)
        XCTAssertTrue(profiles.allSatisfy { $0.kind == .headphones && !$0.name.isEmpty && !$0.filters.isEmpty })
        let airpods = try XCTUnwrap(profiles.first { $0.name == "AirPods Max" })
        XCTAssertEqual(airpods.group, "Apple")
        XCTAssertTrue(airpods.shaping)
        XCTAssertEqual(airpods.id, "headphones:apple-airpods-max")
    }

    func testTuningsAreTheSevenPlainCurves() {
        XCTAssertEqual(EqTunings.all.map(\.name), ["Flat", "Bass", "Warm", "Vocal", "Bright", "Quiet room", "Late night"])
        XCTAssertFalse(EqTunings.flat.shaping)
        XCTAssertTrue(EqTunings.all.dropFirst().allSatisfy(\.shaping))
        XCTAssertEqual(EqTunings.all.map(\.id).count, Set(EqTunings.all.map(\.id)).count)
    }

    func testAnImportedProfileKeepsItsTextAsFilters() throws {
        let profile = try XCTUnwrap(EqStore.importedProfile(name: "My curve", text: "Filter 1: ON PK Fc 105 Hz Gain -3 dB Q 0.7"))
        XCTAssertEqual(profile.kind, .imported)
        XCTAssertTrue(profile.id.hasPrefix("imported:"))
        XCTAssertNil(EqStore.importedProfile(name: "Nope", text: "nothing here"))
    }

    func testCurveGeometryMatchesTheAndroidMath() {
        XCTAssertEqual(EqMathCurve.across(20), 0, accuracy: 0.001)
        XCTAssertEqual(EqMathCurve.across(20_000), 1, accuracy: 0.001)
        // A logarithmic axis from 20 Hz to 20 kHz puts 1 kHz at ln(50)/ln(1000), not halfway.
        XCTAssertEqual(EqMathCurve.across(1_000), 0.566, accuracy: 0.01)
        let bass = EqTunings.all[1].filters
        XCTAssertGreaterThan(EqMathCurve.peakDb(bass, fs: 48_000), 5)
    }
}
