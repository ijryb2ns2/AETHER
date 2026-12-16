// YTSourceMappingTests.swift — AETHERCoreTests
// The parser's answers, mapped to the model the pages draw: an album keeps its songs in
// track order and lends each row its own art and its own list; a playlist keeps its order
// and knows whether the listener can edit it; an artist keeps every shelf the service sent.
// GPL-3.0 — AETHER.

import XCTest
@testable import AETHERCore

final class YTSourceMappingTests: XCTestCase {
    private func fixture(_ name: String) throws -> Any {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
                                "missing fixture \(name)")
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(YTJson.parse(data), "unreadable fixture \(name)")
    }

    func testAnAlbumPageKeepsItsSongsInTrackOrderAndLendsThemItsOwnArt() throws {
        let collection = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        let page = YTMapping.albumPage(collection, browseId: "MPREb_naadham")

        XCTAssertEqual(page.album.title, "Naadham En Jeevane")
        XCTAssertEqual(page.tracks.count, 9)
        XCTAssertEqual(page.details, "9 songs • 43 minutes")
        XCTAssertEqual(page.tracks.first?.id.key, "NE9NAors5A4")
        XCTAssertEqual(page.tracks.first?.durationMs, 283_000)
        // A row of an album is the album's: its title, its list, its art.
        XCTAssertEqual(page.tracks.first?.album?.title, "Naadham En Jeevane")
        XCTAssertEqual(page.tracks.first?.context?.key, collection.playlistId)
        XCTAssertFalse(page.album.artwork.isEmpty)
        XCTAssertEqual(page.album.year, 2026)
    }

    func testAPlaylistPageKeepsItsOrderAndKnowsWhoseItIs() throws {
        let collection = try XCTUnwrap(YTMusicParser.collection(try fixture("playlist_chart"), albumPage: false))
        let page = YTMapping.playlistPage(collection, playlistId: "VLPL4fGSI1pDJn6O1LS0XSdF3RyO0Rq_LDe")

        XCTAssertEqual(page.playlist.id.key, "VLPL4fGSI1pDJn6O1LS0XSdF3RyO0Rq_LDe")
        XCTAssertEqual(page.playlist.title, "Trending 20 India")
        XCTAssertEqual(page.tracks.count, 20)
        XCTAssertEqual(page.tracks.first?.id.key, "BPZkZpGMpXA")
        XCTAssertFalse(page.editable, "a chart is nobody's playlist")
        // A row keeps the list the service says it plays from, which is the chart itself —
        // not the id we happened to call the page with.
        XCTAssertEqual(page.tracks.last?.context?.key, collection.playlistId)
    }

    func testAnArtistPageKeepsEveryShelfItsTopSongsAndItsOwnLine() throws {
        let parsed = try XCTUnwrap(YTMusicParser.artist(try fixture("artist")))
        let page = YTMapping.artistPage(parsed, browseId: "UC_alka")

        XCTAssertEqual(page.artist.name, "Alka Yagnik")
        XCTAssertEqual(page.monthlyAudience, "657M monthly audience")
        XCTAssertEqual(page.subscribers, "2.31M")
        XCTAssertEqual(page.topTracks.count, parsed.songs.count)
        XCTAssertEqual(page.sections.count, parsed.shelves.count)
        XCTAssertTrue(page.sections.contains { $0.title == "Top songs" })
        XCTAssertTrue(page.sections.contains { section in
            section.items.contains { if case .album = $0 { return true } else { return false } }
        })
        XCTAssertTrue((page.description ?? "").hasPrefix("Alka Yagnik is"))
    }

    func testACollectionKeepsTheSongsItSaysItHas() throws {
        let collection = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        let page = YTMapping.albumPage(collection, browseId: "MPREb_naadham")
        XCTAssertEqual(page.tracks.count, collection.trackCount)
        XCTAssertEqual(Set(page.tracks.map(\.id.key)).count, page.tracks.count, "no song twice")
    }

    func testEveryRowOfACollectionIsPlayable() throws {
        let collection = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        let page = YTMapping.albumPage(collection, browseId: "MPREb_naadham")
        for track in page.tracks {
            XCTAssertEqual(track.id.source, YTSource.source)
            XCTAssertFalse(track.title.isEmpty)
            XCTAssertTrue(track.available, track.title)
        }
    }

    func testTheSearchFiltersAetherWritesSelectTheKindItNames() {
        // The pages' own labels arrive in the listener's language, so the app writes the
        // filter from the kind: Songs 1, albums 3, artists 4, playlists 7 (SearchFilters.kt).
        for kind in [1, 3, 4, 7] {
            let params = YTSearchFilters.encoded(kind)
            XCTAssertEqual(YTSearchFilters.kindOf(params), kind, "kind \(kind) round-trips")
        }
    }

    func testTheSongsFilterIsTheOneAetherWritesWhenThePageOffersNone() {
        XCTAssertEqual(YTSearchFilters.songs([]), YTSearchFilters.encoded(YTSearchFilters.songsKind))
        let pageFilter = YTSearchFilter(label: "Canciones", params: YTSearchFilters.encoded(1))
        XCTAssertEqual(YTSearchFilters.songs([pageFilter]), pageFilter.params)
    }
}
