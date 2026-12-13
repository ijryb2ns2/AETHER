// FakeLibraryTests.swift — AETHERCoreTests

import XCTest
@testable import AETHERCore

final class FakeLibraryTests: XCTestCase {
    func testTracksAreNonEmptyWithDurations() {
        XCTAssertFalse(FakeLibrary.tracks.isEmpty)
        XCTAssertTrue(FakeLibrary.tracks.allSatisfy { ($0.durationMs ?? 0) > 0 })
    }
    func testIdsAreUnique() {
        let ids = FakeLibrary.tracks.map(\.id.value)
        XCTAssertEqual(Set(ids).count, ids.count)
    }
    func testLookup() {
        let first = FakeLibrary.tracks[0]
        XCTAssertEqual(FakeLibrary.track(id: first.id)?.title, first.title)
        XCTAssertEqual(FakeLibrary.index(of: first.id), 0)
    }
    func testMediaIdParsing() {
        let id = MediaId.of(source: "fake", key: "track-01")
        XCTAssertEqual(id.source, "fake")
        XCTAssertEqual(id.key, "track-01")
    }
    func testPlaybackStateMachine() {
        var s = PlaybackState()
        s.durationMsForProgress = 200_000
        s.play(tracks: FakeLibrary.tracks)
        XCTAssertEqual(s.status, .playing)
        _ = s.tick(dtMs: 1000, durationMs: 200_000)
        XCTAssertEqual(s.positionMs, 1000)
        s.pause()
        XCTAssertEqual(s.status, .paused)
        s.next(tracks: FakeLibrary.tracks)
        XCTAssertEqual(s.trackIndex, 1)
        XCTAssertEqual(s.positionMs, 0)
    }
}
