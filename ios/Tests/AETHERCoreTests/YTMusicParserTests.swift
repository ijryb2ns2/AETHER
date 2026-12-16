// YTMusicParserTests.swift — AETHERCoreTests
// The Swift parser against the same recorded answers the Android tests use
// (ytmusic/src/test/resources/fixtures, a guest capture in India on 2026-11-03; copied to
// Fixtures/ here). When the service changes shape, recapture with `./gradlew :ytmusic:liveCheck`
// first. Cases mirror ytmusic/src/test/.../ParserFixturesTest.kt, SearchTest.kt,
// SearchLengthsTest.kt and AccountEditTest.kt.

import XCTest
@testable import AETHERCore

final class YTMusicParserTests: XCTestCase {
    private func fixture(_ name: String) throws -> Any {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
                                "missing fixture \(name)")
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(YTJson.parse(data), "unreadable fixture \(name)")
    }

    private func songs(_ items: [YTItem]) -> [YTSong] {
        items.compactMap { item in if case .song(let s) = item { return s } else { return nil } }
    }
    private func albums(_ items: [YTItem]) -> [YTAlbum] {
        items.compactMap { item in if case .album(let a) = item { return a } else { return nil } }
    }
    private func artists(_ items: [YTItem]) -> [YTArtist] {
        items.compactMap { item in if case .artist(let a) = item { return a } else { return nil } }
    }
    private func playlists(_ items: [YTItem]) -> [YTPlaylist] {
        items.compactMap { item in if case .playlist(let p) = item { return p } else { return nil } }
    }
    private func links(_ items: [YTItem]) -> [YTLink] {
        items.compactMap { item in if case .link(let l) = item { return l } else { return nil } }
    }
    private func podcasts(_ items: [YTItem]) -> [YTPodcast] {
        items.compactMap { item in if case .podcast(let p) = item { return p } else { return nil } }
    }

    // MARK: Home

    func testHomeHasItsChipsBackgroundQuickPicksAndAContinuation() throws {
        let home = YTMusicParser.home(try fixture("home"))
        XCTAssertEqual(home.chips.map(\.title),
                       ["Podcasts", "Romance", "Feel good", "Relax", "Party", "Energize", "Workout", "Commute", "Sad", "Focus", "Sleep"])
        XCTAssertTrue(home.chips.allSatisfy { $0.destination.browseId == YouTubeMusic.home && $0.destination.params != nil })
        XCTAssertFalse(home.background.isEmpty)
        let quickPicks = try XCTUnwrap(home.shelves.first)
        XCTAssertEqual(quickPicks.title, "Quick picks")
        XCTAssertEqual(quickPicks.style, .rows)
        XCTAssertGreaterThanOrEqual(quickPicks.items.count, 10)
        let first = try XCTUnwrap(songs(quickPicks.items).first)
        XCTAssertEqual(first.kind, .song)
        XCTAssertFalse(first.artists.isEmpty)
        XCTAssertNotNil(first.plays)
        // Tapping a quick pick plays its radio, as the page says.
        XCTAssertEqual(first.watchTarget, YTWatchTarget(videoId: first.videoId, playlistId: "RDAMVM\(first.videoId)", params: "wAEB"))
        XCTAssertNotNil(home.continuation)
    }

    func testHomeContinuesWithShelvesThatCarryStraplines() throws {
        let more = YTMusicParser.home(try fixture("home_continuation"))
        XCTAssertTrue(more.chips.isEmpty)
        let dancing = try XCTUnwrap(more.shelves.first { $0.title == "Dancing on your own" })
        XCTAssertEqual(dancing.strapline, "DANCE YOUR STRESS AWAY")
        XCTAssertFalse(dancing.items.isEmpty)
        XCTAssertTrue(dancing.items.allSatisfy { if case .playlist = $0 { return true } else { return false } })
        XCTAssertNotNil(more.continuation)
    }

    func testAChipFiltersHome() throws {
        let relax = YTMusicParser.home(try fixture("home_chip_relax"))
        let first = try XCTUnwrap(relax.shelves.first)
        XCTAssertEqual(first.title, "Coffee shop blends")
        XCTAssertEqual(first.strapline, "FOR RELAXING")
    }

    // MARK: Explore, charts, moods, pages of shelves

    func testExploreHasItsFourEntriesAndItsShelves() throws {
        let explore = YTMusicParser.explore(try fixture("explore"))
        XCTAssertEqual(explore.links.map(\.title), ["New releases", "Charts", "Moods & genres", "Podcasts"])
        XCTAssertEqual(explore.links.map(\.destination.browseId),
                       ["FEmusic_new_releases", "FEmusic_charts", "FEmusic_moods_and_genres", "FEmusic_non_music_audio"])
        XCTAssertTrue(explore.links.allSatisfy { $0.icon != nil })
        let titles = explore.shelves.map(\.title)
        for expected in ["New albums & singles", "Moods & genres", "Popular episodes", "Trending", "New music videos"] {
            XCTAssertTrue(titles.contains(expected), "\(titles)")
        }
        let newAlbums = try XCTUnwrap(explore.shelves.first { $0.title == "New albums & singles" })
        XCTAssertTrue(newAlbums.items.allSatisfy { if case .album = $0 { return true } else { return false } })
        let moodShelf = try XCTUnwrap(explore.shelves.first { $0.title == "Moods & genres" })
        XCTAssertTrue(moodShelf.items.allSatisfy { if case .link(let l) = $0 { return l.color != nil } else { return false } })
        let episodes = try XCTUnwrap(explore.shelves.first { $0.title == "Popular episodes" }).items
        XCTAssertFalse(episodes.isEmpty)
        let episodeSongs = songs(episodes)
        XCTAssertEqual(episodeSongs.count, episodes.count)
        XCTAssertTrue(episodeSongs.allSatisfy { $0.kind == .episode })
        // Videos that open a page of their own (MPED…) still play from their thumbnail.
        let videos = try XCTUnwrap(explore.shelves.first { $0.title == "New music videos" })
        XCTAssertTrue(videos.wide)
        XCTAssertGreaterThanOrEqual(videos.items.count, 20)
        XCTAssertEqual(songs(videos.items).count, videos.items.count)
    }

    func testChartsKnowTheirCountryAndEveryCountryOffered() throws {
        let india = YTMusicParser.charts(try fixture("charts_in"))
        XCTAssertEqual(india.country, YTCountry("IN", "India"))
        XCTAssertGreaterThanOrEqual(india.countries.count, 60, "\(india.countries.count) countries")
        XCTAssertTrue(india.countries.contains(YTCountry("ZZ", "Global")))
        XCTAssertTrue(india.countries.contains(YTCountry("US", "United States")))
        XCTAssertEqual(india.shelves.map(\.title), ["Video charts", "Languages", "Top artists"])
        XCTAssertEqual(playlists(india.shelves[0].items).count, india.shelves[0].items.count)
        let artistItems = try XCTUnwrap(india.shelves.first { $0.title == "Top artists" }).items
        let chartArtists = artists(artistItems)
        XCTAssertEqual(chartArtists.count, 40)
        XCTAssertEqual(chartArtists.count, artistItems.count)
        XCTAssertTrue(chartArtists.allSatisfy { $0.subtitle != nil })

        let us = YTMusicParser.charts(try fixture("charts_us"))
        XCTAssertEqual(us.country?.code, "US")
        XCTAssertTrue(us.shelves.contains { $0.title == "Genres" })
        let weekly = try XCTUnwrap(us.shelves.first { $0.title == "Weekly top podcast shows" })
        XCTAssertEqual(podcasts(weekly.items).count, weekly.items.count)
    }

    func testMoodsAndGenresComeInColouredGroups() throws {
        let groups = YTMusicParser.moods(try fixture("moods"))
        XCTAssertEqual(groups.map(\.title), ["Moods & moments", "Genres"])
        let all = groups.flatMap(\.moods)
        XCTAssertGreaterThanOrEqual(all.count, 40)
        XCTAssertTrue(all.allSatisfy { $0.color != nil && $0.destination.browseId == "FEmusic_moods_and_genres_category" && $0.destination.params != nil })
    }

    func testAMoodIsAPageOfPlaylistShelves() throws {
        let chill = YTMusicParser.browsePage(try fixture("mood_chill"))
        XCTAssertEqual(chill.title, "Chill")
        XCTAssertGreaterThanOrEqual(chill.shelves.count, 10)
        XCTAssertTrue(chill.shelves.allSatisfy { shelf in shelf.items.allSatisfy { if case .playlist = $0 { return true } else { return false } } })
    }

    func testNewReleasesAndPodcastsArePagesOfShelves() throws {
        let releases = YTMusicParser.browsePage(try fixture("new_releases"))
        XCTAssertEqual(releases.title, "New releases")
        let albumsShelf = try XCTUnwrap(releases.shelves.first { $0.title == "Albums & singles" })
        XCTAssertEqual(albums(albumsShelf.items).count, albumsShelf.items.count)
        let podcastsPage = YTMusicParser.browsePage(try fixture("podcasts"))
        let firstShelf = try XCTUnwrap(podcastsPage.shelves.first)
        XCTAssertEqual(podcasts(firstShelf.items).count, firstShelf.items.count)
        let rest = podcastsPage.shelves.dropFirst().flatMap(\.items)
        let restSongs = songs(rest)
        XCTAssertEqual(restSongs.count, rest.count)
        XCTAssertTrue(restSongs.allSatisfy { $0.kind == .episode })
    }

    // MARK: Albums, playlists, artists

    func testAnAlbumHasItsTracksCountsAndPlaylist() throws {
        let album = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        XCTAssertEqual(album.title, "Naadham En Jeevane")
        XCTAssertEqual(album.subtitle, "Album • 2026")
        XCTAssertEqual(album.secondSubtitle, "9 songs • 43 minutes")
        XCTAssertEqual(album.trackCount, 9)
        XCTAssertEqual(album.tracks.count, 9)
        XCTAssertEqual(album.year, 2026)
        let first = album.tracks[0]
        XCTAssertEqual(first.videoId, "NE9NAors5A4")
        XCTAssertEqual(first.durationMs, 283_000)
        XCTAssertEqual(first.plays, "15K plays")
        XCTAssertEqual(try XCTUnwrap(album.playlistId), "OLAK5uy_nLS6DfIQbCpfDd5f6RjImyxFwDSuhsGkM")
        XCTAssertTrue(album.isAlbum)
    }

    // The album's answer carries no playlistId on the shelf, only one per track: the album's own
    // list twenty times, and each track's radio once. The list has to be the album, not a radio.
    func testAnAlbumsListIsTheOneEveryTrackReplaysFrom() throws {
        let album = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        let id = try XCTUnwrap(album.playlistId)
        XCTAssertTrue(id.hasPrefix("OLAK5uy_"), id)
        // Every track's radio is RDAMVM<videoId>; none of those is the album.
        XCTAssertFalse(album.tracks.contains { "RDAMVM\($0.videoId)" == id })
        // Said again: a page parsed twice gives the same list.
        let again = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        XCTAssertEqual(again.playlistId, id)
    }

    func testAChartIsAPlaylistOfTwenty() throws {
        let chart = try XCTUnwrap(YTMusicParser.collection(try fixture("playlist_chart"), albumPage: false))
        XCTAssertEqual(chart.title, "Trending 20 India")
        XCTAssertEqual(chart.tracks.count, 20)
        XCTAssertEqual(chart.tracks.first?.videoId, "BPZkZpGMpXA")
        XCTAssertFalse(chart.editable)
    }

    func testAnArtistHasTheirAudienceDescriptionAndEveryShelf() throws {
        let artist = try XCTUnwrap(YTMusicParser.artist(try fixture("artist")))
        XCTAssertEqual(artist.name, "Alka Yagnik")
        XCTAssertEqual(artist.monthlyAudience, "657M monthly audience")
        XCTAssertEqual(artist.subscribers, "2.31M")
        XCTAssertTrue(try XCTUnwrap(artist.description).hasPrefix("Alka Yagnik is"))
        let titles = artist.shelves.map(\.title)
        for expected in ["Top songs", "Albums", "Singles & EPs", "Videos", "Featured on", "Fans might also like"] {
            XCTAssertTrue(titles.contains(expected), "\(titles)")
        }
        XCTAssertEqual(artist.songs.count, 5)
        XCTAssertFalse(artist.albums.isEmpty)
        XCTAssertFalse(artist.singles.isEmpty)
        XCTAssertFalse(artist.related.isEmpty)
        XCTAssertNotNil(artist.radio)
    }

    // MARK: Search

    func testEveryChipTheServiceSendsSaysWhatItSelectsInItsParameters() throws {
        let chips = YTMusicParser.search(try fixture("search")).filters
        let kinds = chips.map { "\($0.label)=\(String(describing: YTSearchFilters.kindOf($0.params)))" }
        let expected = ["Songs=Optional(1)", "Videos=Optional(2)", "Albums=Optional(3)", "Artists=Optional(4)",
                        "Featured playlists=Optional(7)", "Community playlists=Optional(8)", "Episodes=Optional(9)",
                        "Podcasts=Optional(10)", "Profiles=Optional(11)"]
        XCTAssertEqual(Set(kinds), Set(expected), "\(kinds)")
    }

    func testTheSongsFilterIsFoundByItsParametersInAnyLanguageNeverByItsLabel() throws {
        let chips = YTMusicParser.search(try fixture("search")).filters
        let spanish = chips.map { chip -> YTSearchFilter in
            let label: String
            switch chip.label {
            case "Songs": label = "Canciones"
            case "Videos": label = "Vídeos"
            case "Albums": label = "Álbumes"
            default: label = chip.label + " (es)"
            }
            return YTSearchFilter(label: label, params: chip.params)
        }
        let songsParams = try XCTUnwrap(chips.first { $0.label == "Songs" }).params
        XCTAssertEqual(songsParams, YTSearchFilters.songs(spanish))
    }

    func testWithoutTheAnswersFiltersAetherWritesTheSongsFilterItself() {
        XCTAssertEqual(YTSearchFilters.songs([]), "EgWKAQIIAQ%3D%3D")
        XCTAssertEqual(YTSearchFilters.kindOf(YTSearchFilters.encoded(YTSearchFilters.songsKind)), YTSearchFilters.songsKind)
    }

    func testParametersThatArentAFiltersAreNoKindAtAllAndNeverThrow() {
        for junk in ["", "!!!", "%ZZ", "%", "AAAA", "EgWK", "/////w%3D%3D", "Eg%3D%3D"] {
            XCTAssertNil(YTSearchFilters.kindOf(junk), "\"\(junk)\"")
        }
    }

    func testSearchHasItsFiltersAndAMixedList() throws {
        let search = YTMusicParser.search(try fixture("search"))
        let labels = search.filters.map(\.label)
        for expected in ["Songs", "Videos", "Albums", "Artists", "Community playlists", "Featured playlists", "Episodes", "Podcasts"] {
            XCTAssertTrue(labels.contains(expected), "\(labels)")
        }
        XCTAssertGreaterThanOrEqual(search.items.count, 10)
        XCTAssertFalse(songs(search.items).isEmpty)
        XCTAssertFalse(artists(search.items).isEmpty)
        XCTAssertFalse(albums(search.items).isEmpty)
    }

    func testSongsSearchedAloneComeAsSongsExplicitOnesMarkedWithMoreToFollow() throws {
        let page = YTMusicParser.search(try fixture("search_songs_explicit"))
        let found = songs(page.items)
        XCTAssertEqual(found.count, 20)
        XCTAssertTrue(found.allSatisfy { $0.kind == .song })
        let first = try XCTUnwrap(found.first)
        XCTAssertEqual(first.title, "Not Like Us")
        XCTAssertTrue(first.explicit, "Not Like Us carries the explicit badge")
        XCTAssertFalse(found[1].explicit, "\(found[1].title) carries none")
        XCTAssertGreaterThanOrEqual(found.filter(\.explicit).count, 4)
        XCTAssertNotNil(page.continuation)
    }

    func testATopResultsSongsAreCreditedToTheArtistTheCardIs() throws {
        let page = YTMusicParser.search(try fixture("search_mixed_pinkpantheress"))
        let card = try XCTUnwrap(artists(page.items).first)
        XCTAssertEqual(card.title, "PinkPantheress")
        let cardSongs = Array(songs(page.items).prefix(3))
        XCTAssertEqual(cardSongs.map(\.title), ["Stateside", "Stars", "Boy's a liar Pt. 2"])
        for s in cardSongs {
            XCTAssertEqual(s.artists, [YTRef("PinkPantheress", card.browseId)], s.title)
        }
        let row = try XCTUnwrap(songs(page.items).first { $0.title == "True romance" })
        XCTAssertEqual(row.artists.map(\.name), ["PinkPantheress"])
    }

    func testSongsSearchedAloneCarryWhoMadeThemTheAlbumAndTheLength() throws {
        let found = songs(YTMusicParser.search(try fixture("search_songs_pinkpantheress")).items)
        let liar = try XCTUnwrap(found.first { $0.title == "Boy's a liar Pt. 2" })
        XCTAssertEqual(liar.artists.map(\.name), ["PinkPantheress", "Ice Spice"])
        XCTAssertEqual(liar.durationMs, 132_000)
        XCTAssertNotNil(liar.album)
    }

    func testSuggestionsHaveQueriesAndItems() throws {
        let s = YTMusicParser.suggestions(try fixture("suggestions"))
        XCTAssertTrue(s.queries.contains("arijit singh"))
        XCTAssertFalse(s.items.isEmpty)
    }

    // MARK: Queue lengths (SearchLengthsTest)

    func testTheMixedAnswerLeavesMostOfItsSongsWithoutALengthAndAQueueHasEveryOne() throws {
        let mixed = songs(YTMusicParser.search(try fixture("search_mixed_espresso")).items)
        let untimed = mixed.filter { $0.durationMs == nil }
        XCTAssertGreaterThanOrEqual(untimed.count, 8, "only \(untimed.count) of \(mixed.count) without a length")
        let lengths = YTMusicParser.lengths(try fixture("queue_espresso"))
        for s in untimed { XCTAssertNotNil(lengths[s.videoId], "\(s.title) (\(s.videoId))") }
        // As the Songs filter gives them: Kizo's 2:10, the video's 3:21.
        XCTAssertEqual(lengths["O9dm7oje6i8"], 130_000)
        XCTAssertEqual(lengths["eVli-tstM5E"], 201_000)
    }

    // MARK: Account edits (AccountEditTest)

    func testTheListenersOwnPlaylistComesInTheHeaderThatOffersToEditIt() throws {
        // The header offers to edit; the rows sit in `secondaryContents`, as the page sends them.
        let json = try XCTUnwrap(YTJson.parse(#"{"contents":{"twoColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"musicEditablePlaylistDetailHeaderRenderer":{"header":{"musicResponsiveHeaderRenderer":{"title":{"runs":[{"text":"Late nights"}]}}}}}]}}}}],"secondaryContents":{"sectionListRenderer":{"contents":[{"musicPlaylistShelfRenderer":{"playlistId":"PLabc","contents":[{"musicResponsiveListItemRenderer":{"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Espresso","navigationEndpoint":{"watchEndpoint":{"videoId":"eVli-tstM5E"}}}]}}}],"playlistItemData":{"videoId":"eVli-tstM5E","playlistSetVideoId":"56B44F6D10557CC6"}}}]}}]}}}}}"#))
        let mine = try XCTUnwrap(YTMusicParser.collection(json, albumPage: false))
        XCTAssertTrue(mine.editable)
        XCTAssertEqual(mine.title, "Late nights")
        XCTAssertEqual(mine.tracks.count, 1)
        XCTAssertEqual(mine.tracks[0].setVideoId, "56B44F6D10557CC6")
    }

    func testANewPlaylistsIdAndWhetherAnEditTook() throws {
        XCTAssertEqual(YTMusicParser.createdPlaylist(try XCTUnwrap(YTJson.parse(#"{"playlistId":"PLtest123"}"#))), "PLtest123")
        XCTAssertNil(YTMusicParser.createdPlaylist(try XCTUnwrap(YTJson.parse(#"{"responseContext":{}}"#))))
        XCTAssertTrue(YTMusicParser.edited(try XCTUnwrap(YTJson.parse(#"{"status":"STATUS_SUCCEEDED","playlistEditResults":[]}"#))))
        XCTAssertFalse(YTMusicParser.edited(try XCTUnwrap(YTJson.parse(#"{"status":"STATUS_FAILED"}"#))))
        XCTAssertFalse(YTMusicParser.edited(try XCTUnwrap(YTJson.parse("{}"))))
    }

    // MARK: Artwork

    func testArtworkIsAskedBiggerWhereTheHostResizes() {
        let small = [YTThumbnail(url: "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj", width: 120, height: 120)]
        XCTAssertEqual(small.urlFor(544), "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj")
        let avatar = [YTThumbnail(url: "https://yt3.ggpht.com/xyz=s88-c-k-c0x00ffffff-no-rj", width: 88, height: 88)]
        XCTAssertEqual(avatar.urlFor(600), "https://yt3.ggpht.com/xyz=s600-c-k-c0x00ffffff-no-rj")
        let still = [YTThumbnail(url: "https://i.ytimg.com/vi/id/hqdefault.jpg", width: 480, height: 360)]
        XCTAssertEqual(still.urlFor(1000), "https://i.ytimg.com/vi/id/hqdefault.jpg")
    }

    func testToArtworkAddsResizedSizesForGoogleHostsOnly() {
        let thumbs = [YTThumbnail(url: "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj", width: 120, height: 120)]
        let art = thumbs.toArtwork()
        XCTAssertEqual(art.sizes.map(\.width), [120, 226, 544, 1080, 1440])
        XCTAssertEqual(art.url(px: 544), "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj")
        let still = [YTThumbnail(url: "https://i.ytimg.com/vi/id/hqdefault.jpg", width: 480, height: 360)]
        XCTAssertEqual(still.toArtwork().sizes.map(\.width), [480])
    }

    // MARK: Mapping

    func testYtmSongMapsToATrackWithAQualifiedIdContextAndArtwork() throws {
        let album = try XCTUnwrap(YTMusicParser.collection(try fixture("album"), albumPage: true))
        let page = YTMapping.albumPage(album, browseId: "MPREtest")
        let first = try XCTUnwrap(page.tracks.first)
        XCTAssertEqual(first.id, MediaId("ytm:NE9NAors5A4"))
        XCTAssertEqual(first.id.source, "ytm")
        XCTAssertEqual(first.album?.title, "Naadham En Jeevane")
        XCTAssertEqual(first.album?.id, MediaId("ytm:MPREtest"))
        XCTAssertEqual(first.durationMs, 283_000)
        XCTAssertFalse(first.artists.isEmpty)
        XCTAssertNotNil(first.context?.key)
        XCTAssertEqual(first.kind, .song)
        XCTAssertEqual(page.details, "9 songs • 43 minutes")
    }

    func testPlaylistPageKeepsTheListenersPlaylistEditableAndTagsTracksWithItsContext() throws {
        let chart = try XCTUnwrap(YTMusicParser.collection(try fixture("playlist_chart"), albumPage: false))
        let page = YTMapping.playlistPage(chart, playlistId: "PLchart")
        XCTAssertEqual(page.playlist.id, MediaId("ytm:PLchart"))
        XCTAssertEqual(page.tracks.count, 20)
        // A row that names the queue it came in keeps it, as the Android mapping does.
        XCTAssertEqual(page.tracks[0].context?.key, "OLAK5uy_lSTp1DIuzZBUyee3kDsXwPgP25WdfwB40")
        XCTAssertFalse(page.editable)

        // A row that names none plays in the page's playlist.
        let bare = YTCollection(title: "Late nights", subtitle: nil, secondSubtitle: nil, description: nil,
                                artists: [], year: nil, thumbnails: [], tracks: [YTSong(videoId: "abc123", title: "Espresso", artists: [])],
                                playlistId: "PLabc", trackCount: 1, continuation: nil, isAlbum: false, editable: true)
        let mine = YTMapping.playlistPage(bare, playlistId: "PLmine")
        XCTAssertEqual(mine.tracks.first?.context?.key, "PLmine")
        XCTAssertTrue(mine.editable)
    }

    func testHomeFeedMapsChipsBackdropAndSections() throws {
        let feed = YTMapping.feed(YTMusicParser.home(try fixture("home")))
        XCTAssertEqual(feed.filters.map(\.title).prefix(3).map { $0 }, ["Podcasts", "Romance", "Feel good"])
        XCTAssertTrue(feed.filters.allSatisfy { $0.destination.source == "ytm" && $0.destination.key == "FEmusic_home" })
        XCTAssertFalse(feed.backdrop.isEmpty)
        XCTAssertEqual(feed.sections.first?.title, "Quick picks")
        XCTAssertEqual(feed.sections.first?.style, .rows)
        XCTAssertNotNil(feed.next)
    }
}
