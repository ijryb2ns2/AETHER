import XCTest
@testable import AETHERCore

final class LrcLyricsTests: XCTestCase {
    func testParsesLineTimestampsAndDerivesEndTimes() {
        let lines = LrcLyricsParser.parse("[00:01.25]First line\n[01:02.3]Second line")
        XCTAssertEqual(lines.map(\.startMs), [1_250, 62_300])
        XCTAssertEqual(lines.map(\.text), ["First line", "Second line"])
        XCTAssertEqual(lines[0].endMs, 62_300)
        XCTAssertNil(lines[1].endMs)
    }

    func testMultipleTimestampsDuplicateTextAtEachTime() {
        let lines = LrcLyricsParser.parse("[00:01.00][00:02.00]Repeated")
        XCTAssertEqual(lines.map(\.startMs), [1_000, 2_000])
        XCTAssertEqual(lines.map(\.text), ["Repeated", "Repeated"])
    }

    func testIgnoresMalformedAndMetadataOnlyRows() {
        let lines = LrcLyricsParser.parse("[ar:Artist]\n[00:72.00]invalid\nnot timed")
        XCTAssertTrue(lines.isEmpty)
    }

    func testHundredthAndThousandthFractionsBecomeMilliseconds() {
        let lines = LrcLyricsParser.parse("[00:03.4]A\n[00:04.56]B\n[00:05.789]C")
        XCTAssertEqual(lines.map(\.startMs), [3_400, 4_560, 5_789])
    }
}
