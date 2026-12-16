// PlaylistTextTests.swift — AETHERCoreTests
// GPL-3.0 — AETHER.

import XCTest
@testable import AETHERCore

final class PlaylistTextTests: XCTestCase {
    func testM3U8KeepsWhatItWasGiven() {
        let entries = [
            PlaylistText.Entry(title: "Blue in Green", artist: "Miles Davis", durationMs: 337_000, videoID: "abc123def45"),
            PlaylistText.Entry(title: "Naima", artist: "John Coltrane", durationMs: 265_000),
        ]
        let text = PlaylistText.m3u8(name: "Late", entries: entries)
        XCTAssertTrue(text.hasPrefix("#EXTM3U"))
        XCTAssertTrue(text.contains("#EXTINF:337,Miles Davis - Blue in Green"))
        XCTAssertTrue(text.contains("https://music.youtube.com/watch?v=abc123def45"))

        let back = PlaylistText.parse(text)
        XCTAssertEqual(back.count, 2)
        XCTAssertEqual(back[0].title, "Blue in Green")
        XCTAssertEqual(back[0].artist, "Miles Davis")
        XCTAssertEqual(back[0].durationMs, 337_000)
        XCTAssertEqual(back[0].videoID, "abc123def45")
        XCTAssertEqual(back[1].title, "Naima")
    }

    func testM3U8TakesTheLastDashAsTheBreak() {
        let text = "#EXTM3U\n#EXTINF:200,Godspeed You! Black Emperor - Storm\n"
        let parsed = PlaylistText.parse(text)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].artist, "Godspeed You! Black Emperor")
        XCTAssertEqual(parsed[0].title, "Storm")
    }

    func testCsvQuotesWhatNeedsQuotingAndReadsItBack() {
        let entries = [
            PlaylistText.Entry(title: "Hello, Goodbye", artist: "The \"Quotes\"", durationMs: 180_000),
            PlaylistText.Entry(title: "Plain", artist: "Nobody"),
        ]
        let text = PlaylistText.csv(entries: entries)
        XCTAssertTrue(text.hasPrefix("Title,Artist,Duration (ms)"))
        let back = PlaylistText.parse(text)
        XCTAssertEqual(back.count, 2)
        XCTAssertEqual(back[0].title, "Hello, Goodbye")
        XCTAssertEqual(back[0].artist, "The \"Quotes\"")
        XCTAssertEqual(back[0].durationMs, 180_000)
        XCTAssertEqual(back[1].title, "Plain")
    }

    func testSpotifyStyleCsvLosesItsHeaderAndKeepsArtist() {
        let text = """
        Track name,Artist name,Album
        "Dreams","Fleetwood Mac","Rumours"
        "Once in a Lifetime","Talking Heads","Remain in Light"
        """
        let parsed = PlaylistText.parse(text)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed.map(\.title), ["Dreams", "Once in a Lifetime"])
        XCTAssertEqual(parsed[0].artist, "Fleetwood Mac")
    }

    func testAPlainListIsOneSongALine() {
        let parsed = PlaylistText.parse("An Ending (Ascent)\nWeightless\n")
        XCTAssertEqual(parsed.map(\.title), ["An Ending (Ascent)", "Weightless"])
        XCTAssertEqual(parsed[0].artist, "")
    }

    func testTheSameSongTwiceIsKeptOnce() {
        let text = "#EXTM3U\n#EXTINF:1,A - X\n#EXTINF:1,A - X\n#EXTINF:1,A - Y\n"
        XCTAssertEqual(PlaylistText.parse(text).map(\.title), ["X", "Y"])
    }

    func testAnEmptyFileNamesNothing() {
        XCTAssertTrue(PlaylistText.parse("").isEmpty)
        XCTAssertTrue(PlaylistText.parse("   \n\n").isEmpty)
    }
}
