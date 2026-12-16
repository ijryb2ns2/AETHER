// YTMusicParser.swift — AETHERCore
// Turns YouTube Music's JSON answers into items and pages. Direct port of
// ytmusic/.../YouTubeMusicParser.kt (and SearchFilters.kt, Artwork.kt rules live in YTArtwork.swift).
// Tolerant by design: items are recognised by what they link to and how they play rather than by
// where they sit, both older and newer page layouts are read, and anything unrecognisable is
// skipped, never guessed. English labels ("Single", "EP") are only ever a fallback.
// Verified against the recorded fixtures in Tests/AETHERCoreTests/Fixtures.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

public enum YTMusicParser {
    public enum Hint: Sendable { case none, song, video, album, artist, playlist, episode }

    private static let separator = " • "
    private static let separatorRun: [String: Any] = ["text": separator]
    // Unanchored like the Kotlin originals; `matches()` below requires the whole string to match
    // (Kotlin's Regex.matches / matchEntire).
    private static let durationRegex = try! NSRegularExpression(pattern: #"\d{1,2}(:\d{2}){1,2}"#)
    private static let yearRegex = try! NSRegularExpression(pattern: #"(19|20)\d{2}"#)
    private static let severalRegex = try! NSRegularExpression(pattern: #"( & |, | x | and | feat\.? | ft\.? | with )"#,
                                                               options: [.caseInsensitive])
    private static let countRegex = try! NSRegularExpression(pattern: #"([\d,]+)\s+(songs?|tracks?|episodes?)"#)
    private static let greyedOut = "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"
    public static let albumPage = "MUSIC_PAGE_TYPE_ALBUM"
    public static let artistPage = "MUSIC_PAGE_TYPE_ARTIST"
    public static let playlistPage = "MUSIC_PAGE_TYPE_PLAYLIST"
    private static let podcastPage = "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE"
    private static let nonMusicTrackPage = "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE"
    private static let episodePage = "MUSIC_PAGE_TYPE_PODCAST_EPISODE_PAGE"
    private static let userChannelPage = "MUSIC_PAGE_TYPE_USER_CHANNEL"
    private static let libraryArtistPage = "MUSIC_PAGE_TYPE_LIBRARY_ARTIST"
    private static let albumLabels: Set<String> = ["Album", "Single", "EP"]
    private static let typeLabels: Set<String> = ["Song", "Video", "Episode", "Album", "Single", "EP",
                                                  "Artist", "Playlist", "Podcast", "Profile", "Station"]

    // MARK: - Small helpers (Json.kt)

    private static func at(_ value: Any?, _ path: Any...) -> Any? {
        var current: Any? = value
        for step in path {
            if let key = step as? String {
                current = (current as? [String: Any])?[key]
            } else if let index = step as? Int {
                guard let array = current as? [Any], array.indices.contains(index) else { return nil }
                current = array[index]
            } else {
                return nil
            }
            if current == nil { return nil }
        }
        return current
    }

    private static func str(_ value: Any?) -> String? { YTJson.str(value) }
    private static func text(_ value: Any?) -> String? { YTJson.text(value) }
    private static func runs(_ value: Any?) -> [[String: Any]] { YTJson.runs(value) }
    private static func arr(_ value: Any?) -> [Any] { YTJson.arr(value) }
    private static func long(_ value: Any?) -> Int64? { YTJson.long(value) }
    private static func bool(_ value: Any?) -> Bool? { YTJson.bool(value) }
    private static func renderer(_ value: Any?) -> (String, [String: Any])? { YTJson.renderer(value) }
    private static func findFirst(_ value: Any?, _ key: String) -> Any? { YTJson.findFirst(value, key: key) }
    private static func findAll(_ value: Any?, _ key: String, _ limit: Int = Int.max) -> [Any] {
        YTJson.findAll(value, key: key, limit: limit)
    }
    private static func runText(_ run: [String: Any]) -> String { YTJson.runText(run) }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.range == NSRange(text.startIndex..., in: text)
    }

    // MARK: - Single items

    /// Any list, grid or shelf entry, whatever its renderer.
    public static func item(_ entry: Any?, hint: Hint = .none) -> YTItem? {
        guard let (name, r) = renderer(entry) else { return nil }
        switch name {
        case "musicResponsiveListItemRenderer": return responsiveItem(r, hint: hint)
        case "musicTwoRowItemRenderer": return twoRowItem(r)
        case "musicMultiRowListItemRenderer": return multiRowItem(r)
        case "musicNavigationButtonRenderer": return link(r)
        case "playlistPanelVideoRenderer": return panelItem(r)
        case "playlistPanelVideoWrapperRenderer": return at(r, "primaryRenderer").flatMap { item($0, hint: hint) }
        default: return nil
        }
    }

    public static func responsiveItem(_ r: [String: Any], hint: Hint = .none) -> YTItem? {
        let columns = arr(at(r, "flexColumns")).map { at($0, "musicResponsiveListItemFlexColumnRenderer", "text") }
        let titleRuns = columns.first.map { runs($0) } ?? []
        let title = titleRuns.map { runText($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        var detail: [[String: Any]] = []
        let rest = columns.dropFirst().filter { !runs($0).isEmpty }
        for (i, column) in rest.enumerated() {
            if i > 0 { detail.append(separatorRun) }
            detail.append(contentsOf: runs(column))
        }
        let fixed = arr(at(r, "fixedColumns")).compactMap { at($0, "musicResponsiveListItemFixedColumnRenderer", "text").flatMap { text($0) } }
        let thumbs = thumbnails(at(r, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        let play = at(r, "overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint")
        let videoId = str(at(r, "playlistItemData", "videoId"))
            ?? str(at(play, "videoId"))
            ?? titleRuns.lazy.compactMap { str(at($0, "navigationEndpoint", "watchEndpoint", "videoId")) }.first
        let label = detail.first.map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { typeLabels.contains($0) ? $0 : nil }
        let explicit = isExplicit(r)
        let browse = at(r, "navigationEndpoint", "browseEndpoint")
            ?? titleRuns.lazy.compactMap { at($0, "navigationEndpoint", "browseEndpoint") }.first
        let page = browse.flatMap { pageTypeOf($0) }
        // A row that opens a page (an album, a playlist, a show) can still carry a play button: it's the page, not a song.
        if let videoId, browse == nil || page == nonMusicTrackPage || page == episodePage {
            let kind = kindOf(str(findFirst(r, "musicVideoType")), label, hint)
            let durationText = fixed.first { matches(durationRegex, $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                ?? detail.first { matches(durationRegex, runText($0).trimmingCharacters(in: .whitespacesAndNewlines)) }.map(runText)
            let (artists, album) = songPages(r, detail, label)
            return .song(YTSong(
                videoId: videoId, title: title, artists: artists, album: album,
                durationMs: durationText.flatMap { parseDuration($0) }, thumbnails: thumbs, explicit: explicit,
                kind: kind, subtitle: line(detail), plays: playsIn(detail),
                playlistId: str(at(play, "playlistId")), playParams: str(at(play, "params")),
                setVideoId: str(at(r, "playlistItemData", "playlistSetVideoId")),
                playable: str(r["musicItemRendererDisplayPolicy"]) != greyedOut,
                trackNumber: text(at(r, "index")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap(Int.init)))
        }
        guard let browseId = str(at(browse, "browseId")) else { return nil }
        return pageItem(browseId: browseId, page: page, title: title, detail: detail, label: label,
                        thumbs: thumbs, explicit: explicit, hint: hint)
    }

    public static func twoRowItem(_ r: [String: Any]) -> YTItem? {
        let titleRuns = runs(at(r, "title"))
        let title = titleRuns.map { runText($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let detail = runs(at(r, "subtitle"))
        let thumbs = thumbnails(at(r, "thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        let endpoint = at(r, "navigationEndpoint") ?? titleRuns.first.flatMap { at($0, "navigationEndpoint") }
        let label = detail.first.map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { typeLabels.contains($0) ? $0 : nil }
        let explicit = isExplicit(r)
        let browse = at(endpoint, "browseEndpoint")
        let page = browse.flatMap { pageTypeOf($0) }
        // A video or episode can open its own page (MPED…) yet play from its thumbnail's button.
        let watch = at(endpoint, "watchEndpoint")
            ?? ((page == nonMusicTrackPage || page == episodePage)
                ? at(r, "thumbnailOverlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint")
                : nil)
        if let videoId = str(at(watch, "videoId")) {
            let (artists, album) = songPages(r, detail, label)
            return .song(YTSong(
                videoId: videoId, title: title, artists: artists, album: album, thumbnails: thumbs,
                explicit: explicit,
                kind: kindOf(str(findFirst(watch, "musicVideoType")), label, page == nonMusicTrackPage ? .video : .none),
                subtitle: line(detail), plays: playsIn(detail),
                playlistId: str(at(watch, "playlistId")), playParams: str(at(watch, "params"))))
        }
        guard let browseId = str(at(browse, "browseId")) else { return nil }
        return pageItem(browseId: browseId, page: page, title: title, detail: detail, label: label,
                        thumbs: thumbs, explicit: explicit, hint: .none)
    }

    /// A podcast episode's row: title, show, description, and a play button.
    public static func multiRowItem(_ r: [String: Any]) -> YTItem? {
        let watch = at(r, "onTap", "watchEndpoint")
            ?? at(r, "overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint")
        guard let videoId = str(at(watch, "videoId")) else { return nil }
        guard let title = text(at(r, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let detail = runs(at(r, "subtitle"))
        let show = runs(at(r, "secondTitle")).first
        let duration = runs(at(r, "playbackProgress", "musicPlaybackProgressRenderer", "durationText"))
            .map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != separator.trimmingCharacters(in: .whitespacesAndNewlines) }
        let subtitleParts = [line(detail), duration].compactMap { $0 }
        let joinedSubtitle = subtitleParts.joined(separator: separator)
        var artists: [YTRef] = []
        if let show {
            let name = runText(show).trimmingCharacters(in: .whitespacesAndNewlines)
            artists = [YTRef(name, str(at(show, "navigationEndpoint", "browseEndpoint", "browseId")))]
        }
        return .song(YTSong(
            videoId: videoId, title: title,
            artists: artists,
            thumbnails: thumbnails(at(r, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails")),
            kind: .episode,
            subtitle: joinedSubtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joinedSubtitle,
            plays: playsIn(detail)))
    }

    /// A tile: a mood or genre, or one of Explore's entries.
    public static func link(_ r: [String: Any]) -> YTItem? {
        guard let title = text(at(r, "buttonText"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        guard let browse = at(r, "clickCommand", "browseEndpoint") else { return nil }
        guard let browseId = str(at(browse, "browseId")) else { return nil }
        return .link(YTLink(title: title, destination: YTDestination(browseId, str(at(browse, "params"))),
                            color: long(at(r, "solid", "leftStripeColor")),
                            icon: str(at(r, "iconStyle", "icon", "iconType"))))
    }

    /// A row of the watch-next list (a radio, a queue).
    public static func panelItem(_ r: [String: Any]) -> YTItem? {
        guard let videoId = str(r["videoId"]) ?? str(at(r, "navigationEndpoint", "watchEndpoint", "videoId")) else { return nil }
        guard let title = text(at(r, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        var byline = runs(at(r, "longBylineText"))
        if byline.isEmpty { byline = runs(at(r, "shortBylineText")) }
        let (artists, album) = songPages(r, byline, nil)
        let year = byline.lazy.compactMap { run -> Int? in
            let t = runText(run).trimmingCharacters(in: .whitespacesAndNewlines)
            return matches(yearRegex, t) ? Int(t) : nil
        }.first
        return .song(YTSong(
            videoId: videoId, title: title, artists: artists, album: album,
            durationMs: text(at(r, "lengthText")).flatMap { parseDuration($0) },
            thumbnails: thumbnails(at(r, "thumbnail", "thumbnails")),
            explicit: isExplicit(r), kind: kindOf(str(findFirst(r, "musicVideoType")), nil, .none),
            subtitle: line(byline),
            playlistId: str(at(r, "navigationEndpoint", "watchEndpoint", "playlistId")),
            year: year))
    }

    private static func pageItem(browseId: String, page: String?, title: String, detail: [[String: Any]],
                                 label: String?, thumbs: [YTThumbnail], explicit: Bool, hint: Hint) -> YTItem? {
        let kind: Hint
        switch page {
        case albumPage: kind = .album
        case artistPage, libraryArtistPage: kind = .artist
        case playlistPage: kind = .playlist
        case podcastPage:
            return .podcast(YTPodcast(browseId: browseId, title: title,
                                      author: plainParts(detail, label).first, thumbnails: thumbs,
                                      subtitle: line(detail)))
        case .some: return nil   // profiles, episodes' own pages: nothing to browse here
        case .none:
            if browseId.hasPrefix("MPRE") { kind = .album }
            else if browseId.hasPrefix("UC") || browseId.hasPrefix("MPLAUC") { kind = .artist }
            else if browseId.hasPrefix("VL") { kind = .playlist }
            else { kind = hint }
        }
        switch kind {
        case .album:
            return .album(YTAlbum(
                browseId: browseId, title: title, artists: artistsIn(detail, label),
                year: detail.lazy.compactMap { run -> Int? in
                    let t = runText(run).trimmingCharacters(in: .whitespacesAndNewlines)
                    return matches(yearRegex, t) ? Int(t) : nil
                }.first,
                thumbnails: thumbs, explicit: explicit,
                type: label.flatMap { albumLabels.contains($0) ? $0 : nil },
                subtitle: line(detail)))
        case .artist:
            return .artist(YTArtist(browseId: String(browseId.dropFirst("MPLA".count)), title: title,
                                    thumbnails: thumbs, subtitle: line(detail)))
        case .playlist:
            let author = plainParts(detail, label).first {
                count(of: $0) == nil && !$0.hasSuffix(" views")
            }
            let trackCount = detail.lazy.compactMap { run -> Int? in
                count(of: runText(run))
            }.first
            return .playlist(YTPlaylist(playlistId: String(browseId.dropFirst(browseId.hasPrefix("VL") ? 2 : 0)),
                                        title: title, author: author, trackCount: trackCount,
                                        thumbnails: thumbs, subtitle: line(detail)))
        default:
            return nil
        }
    }

    // MARK: - Shelves

    /// A page's blocks as shelves, in order; blocks that hold nothing the app can show are left out.
    public static func shelves(_ blocks: [Any]) -> [YTShelf] {
        blocks.compactMap { shelf($0) }.filter { !$0.items.isEmpty }
    }

    public static func shelf(_ block: Any?) -> YTShelf? {
        guard let (name, r) = renderer(block) else { return nil }
        var header: Any?
        let title: String
        let entries: [Any]
        let more: YTDestination?
        let style: YTShelfStyle
        switch name {
        case "musicCarouselShelfRenderer", "musicImmersiveCarouselShelfRenderer":
            header = renderer(at(r, "header"))?.1
            guard let t = text(at(header, "title")) else { return nil }
            title = t
            entries = arr(at(r, "contents"))
            more = destination(at(header, "moreContentButton", "buttonRenderer", "navigationEndpoint", "browseEndpoint"))
                ?? runs(at(header, "title")).lazy.compactMap { destination(at($0, "navigationEndpoint", "browseEndpoint")) }.first
            let rows = renderer(entries.first)?.0 == "musicResponsiveListItemRenderer"
            style = rows ? .rows : .carousel
        case "musicShelfRenderer":
            header = nil
            guard let t = text(at(r, "title")) else { return nil }
            title = t
            entries = arr(at(r, "contents"))
            more = destination(at(r, "bottomEndpoint", "browseEndpoint"))
                ?? runs(at(r, "title")).lazy.compactMap { destination(at($0, "navigationEndpoint", "browseEndpoint")) }.first
            style = .list
        case "gridRenderer":
            header = nil
            title = text(at(r, "header", "gridHeaderRenderer", "title")) ?? ""
            entries = arr(at(r, "items"))
            more = nil
            style = .grid
        default:
            return nil
        }
        let hint = hintForTitle(title)
        let wide = entries.lazy.compactMap { str(at($0, "musicTwoRowItemRenderer", "aspectRatio")) }
            .first?.contains("16_9") == true
        var items: [YTItem] = []
        var seen = Set<String>()
        for entry in entries {
            guard let found = item(entry, hint: hint) else { continue }
            if seen.insert(identity(found)).inserted { items.append(found) }
        }
        return YTShelf(title: title.trimmingCharacters(in: .whitespacesAndNewlines), items: items,
                       strapline: text(at(header, "strapline")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                       style: style, wide: wide, more: more)
    }

    // MARK: - Home

    public static func home(_ json: Any?) -> YTHomePage {
        let (blocks, continuation, section) = sectionBlocks(json)
        let chips: [YTChip] = arr(at(section, "header", "chipCloudRenderer", "chips")).compactMap { chip in
            guard let c = at(chip, "chipCloudChipRenderer") else { return nil }
            guard let title = text(at(c, "text"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            guard let browse = at(c, "navigationEndpoint", "browseEndpoint") else { return nil }
            guard let destination = destination(browse) else { return nil }
            return YTChip(title: title, destination: destination)
        }
        let background = thumbnails(at(json, "background", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        return YTHomePage(shelves: shelves(blocks), chips: chips, background: background, continuation: continuation)
    }

    // MARK: - Explore, charts, moods and other pages of shelves

    public static func explore(_ json: Any?) -> YTExplorePage {
        let (blocks, _, _) = sectionBlocks(json)
        var links: [YTLink] = []
        var found: [YTShelf] = []
        for block in blocks {
            guard let s = shelf(block) else { continue }
            // Explore's entries are an untitled grid of tiles; everything else is a shelf.
            let allLinks = s.items.allSatisfy { if case .link = $0 { return true } else { return false } }
            if s.style == .grid && s.title.isEmpty && allLinks {
                for item in s.items { if case .link(let l) = item { links.append(l) } }
            } else if !s.items.isEmpty {
                found.append(s)
            }
        }
        return YTExplorePage(links: links, shelves: found)
    }

    /// The charts page. Its countries' codes live in the answer's entity store, its names in the
    /// country menu; the selected one is the menu's own title.
    public static func charts(_ json: Any?) -> YTChartsPage {
        let (blocks, _, _) = sectionBlocks(json)
        var codes: [String: String] = [:]
        var selectedCode: String?
        for m in arr(at(json, "frameworkUpdates", "entityBatchUpdate", "mutations")) {
            guard let choice = at(m, "payload", "musicFormBooleanChoice") else { continue }
            guard let code = str(at(choice, "opaqueToken")) else { continue }
            if let key = str(at(m, "entityKey")) { codes[key] = code }
            if let id = str(at(choice, "id")) { codes[id] = code }
            if bool(at(choice, "selected")) == true { selectedCode = code }
        }
        let menu = findFirst(json, "musicMultiSelectMenuRenderer")
        let countries: [YTCountry] = arr(at(menu, "options")).compactMap { o in
            guard let r = at(o, "musicMultiSelectMenuItemRenderer") else { return nil }
            guard let name = text(at(r, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            guard let key = str(at(r, "formItemEntityKey")), let code = codes[key] else { return nil }
            return YTCountry(code, name)
        }
        let button = text(at(findFirst(json, "musicSortFilterButtonRenderer"), "title"))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let country = countries.first { $0.code == selectedCode } ?? countries.first { $0.name == button }
        return YTChartsPage(country: country, countries: countries, shelves: shelves(blocks))
    }

    public static func moods(_ json: Any?) -> [YTMoodGroup] {
        let (blocks, _, _) = sectionBlocks(json)
        return blocks.compactMap { block -> YTMoodGroup? in
            guard let grid = at(block, "gridRenderer") else { return nil }
            guard let title = text(at(grid, "header", "gridHeaderRenderer", "title"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            let moods = arr(at(grid, "items")).compactMap { entry -> YTLink? in
                if case .link(let l)? = item(entry) { return l }
                return nil
            }
            return moods.isEmpty ? nil : YTMoodGroup(title: title, moods: moods)
        }
    }

    public static func browsePage(_ json: Any?) -> YTBrowsePage {
        let (blocks, continuation, _) = sectionBlocks(json)
        let header = renderer(at(json, "header"))?.1 ?? findFirst(json, "musicResponsiveHeaderRenderer")
        let title = text(at(header, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return YTBrowsePage(title: title, shelves: shelves(blocks), continuation: continuation)
    }

    // MARK: - Search

    public static func search(_ json: Any?) -> YTSearchPage {
        let tabs = arr(at(json, "contents", "tabbedSearchResultsRenderer", "tabs"))
        let section = tabs.lazy.compactMap { at($0, "tabRenderer", "content", "sectionListRenderer") }.first
            ?? at(json, "contents", "sectionListRenderer")
        let filters: [YTSearchFilter] = arr(at(section, "header", "chipCloudRenderer", "chips")).compactMap { chip in
            guard let c = at(chip, "chipCloudChipRenderer") else { return nil }
            guard let params = str(at(c, "navigationEndpoint", "searchEndpoint", "params")) else { return nil }
            guard let label = text(at(c, "text"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            return YTSearchFilter(label: label, params: params)
        }
        var items: [YTItem] = []
        var continuation: YTContinuation?
        var noResults = false
        for block in arr(at(section, "contents")) {
            guard let (name, r) = renderer(block) else { continue }
            switch name {
            case "musicCardShelfRenderer":
                let card = cardItem(r)
                if let card { items.append(card) }
                // A top result's songs are the card's own ("Song • 2:49") and don't name who made
                // them: an artist's or an album's card lends them its artists, by its page, not its words.
                let by: [YTRef]
                switch card {
                case .artist(let a)?: by = [YTRef(a.title, a.browseId)]
                case .album(let a)?: by = a.artists
                default: by = []
                }
                for entry in arr(at(r, "contents")) {
                    guard var found = item(entry) else { continue }
                    if case .song(let s) = found, s.artists.isEmpty, !by.isEmpty {
                        found = .song(YTSong(videoId: s.videoId, title: s.title, artists: by, album: s.album,
                                             durationMs: s.durationMs, thumbnails: s.thumbnails, explicit: s.explicit,
                                             kind: s.kind, subtitle: s.subtitle, plays: s.plays,
                                             playlistId: s.playlistId, playParams: s.playParams, setVideoId: s.setVideoId,
                                             playable: s.playable, trackNumber: s.trackNumber, year: s.year))
                    }
                    items.append(found)
                }
            case "musicShelfRenderer":
                let hint = hintForTitle(text(at(r, "title")))
                for entry in arr(at(r, "contents")) {
                    if let found = item(entry, hint: hint) { items.append(found) }
                }
                if continuation == nil { continuation = continuationOf(r) }
            // Since 2026 the unfiltered results come as one flat list: a section per result.
            case "itemSectionRenderer":
                let contents = arr(at(r, "contents"))
                if contents.contains(where: { renderer($0)?.0 == "messageRenderer" }) { noResults = true }
                for entry in contents {
                    if let found = item(entry) { items.append(found) }
                }
                if continuation == nil { continuation = continuationOf(r) }
            default:
                break
            }
        }
        var seen = Set<String>()
        let distinct = items.filter { seen.insert(identity($0)).inserted }
        return YTSearchPage(items: distinct, filters: filters, continuation: continuation,
                            noResults: noResults && distinct.isEmpty)
    }

    public static func searchContinuation(_ json: Any?, hint: Hint = .none) -> YTPage<YTItem> {
        let (entries, continuation) = continuationEntries(json)
        return YTPage(items: entries.compactMap { item($0, hint: hint) }, continuation: continuation)
    }

    /// The length of every song in a queue's answer by its id.
    public static func lengths(_ json: Any?) -> [String: Int64] {
        var out: [String: Int64] = [:]
        for data in arr(at(json, "queueDatas")) {
            guard let content = at(data, "content") else { continue }
            let wrapper = at(content, "playlistPanelVideoWrapperRenderer")
            var panels: [Any] = []
            if let direct = at(content, "playlistPanelVideoRenderer") { panels.append(direct) }
            if let primary = at(wrapper, "primaryRenderer", "playlistPanelVideoRenderer") { panels.append(primary) }
            for counterpart in arr(at(wrapper, "counterpart")) {
                if let panel = at(counterpart, "counterpartRenderer", "playlistPanelVideoRenderer") { panels.append(panel) }
            }
            for panel in panels {
                guard let id = str(at(panel, "videoId")),
                      let label = text(at(panel, "lengthText")) else { continue }
                guard let ms = parseDuration(label.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
                if out[id] == nil { out[id] = ms }
            }
        }
        return out
    }

    public static func suggestions(_ json: Any?) -> YTSuggestions {
        var queries: [String] = []
        var items: [YTItem] = []
        let entries = arr(at(json, "contents")).flatMap { arr(at($0, "searchSuggestionsSectionRenderer", "contents")) }
        for entry in entries {
            guard let (name, r) = renderer(entry) else { continue }
            if name == "searchSuggestionRenderer" {
                if let q = text(at(r, "suggestion"))?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    queries.append(q)
                }
            } else if let found = item(entry) {
                items.append(found)
            }
        }
        var seenQ = Set<String>()
        var seenI = Set<String>()
        return YTSuggestions(queries: queries.filter { seenQ.insert($0).inserted },
                             items: items.filter { seenI.insert(identity($0)).inserted })
    }

    /// The top result card: an artist, album, song or playlist with its own layout.
    private static func cardItem(_ r: [String: Any]) -> YTItem? {
        guard let titleRun = runs(at(r, "title")).first else { return nil }
        let title = runText(titleRun).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let detail = runs(at(r, "subtitle"))
        let label = detail.first.map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { typeLabels.contains($0) ? $0 : nil }
        let thumbs = thumbnails(at(r, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        let endpoint = at(titleRun, "navigationEndpoint") ?? at(r, "onTap")
        if let videoId = str(at(endpoint, "watchEndpoint", "videoId")) {
            let (artists, album) = songPages(r, detail, label)
            let durationText = detail.first { matches(durationRegex, runText($0).trimmingCharacters(in: .whitespacesAndNewlines)) }.map(runText)
            return .song(YTSong(
                videoId: videoId, title: title, artists: artists, album: album,
                durationMs: durationText.flatMap { parseDuration($0) }, thumbnails: thumbs, explicit: isExplicit(r),
                kind: kindOf(str(findFirst(endpoint, "musicVideoType")), label, .none),
                subtitle: line(detail)))
        }
        guard let browse = at(endpoint, "browseEndpoint") else { return nil }
        guard let browseId = str(at(browse, "browseId")) else { return nil }
        return pageItem(browseId: browseId, page: pageTypeOf(browse), title: title, detail: detail,
                        label: label, thumbs: thumbs, explicit: isExplicit(r), hint: .none)
    }

    // MARK: - Albums and playlists

    public static func collection(_ json: Any?, albumPage: Bool) -> YTCollection? {
        let header = findFirst(json, "musicResponsiveHeaderRenderer")
            ?? findFirst(json, "musicDetailHeaderRenderer")
            ?? renderer(at(json, "header"))?.1
        let title = text(at(header, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shelf = findFirst(json, "musicPlaylistShelfRenderer") ?? findFirst(json, "musicShelfRenderer")
        if title == nil && shelf == nil { return nil }
        let subtitle = runs(at(header, "subtitle"))
        let strapline = runs(at(header, "straplineTextOne"))
        let linkedArtists = (strapline + subtitle).compactMap { pageRef($0, artistPage) ?? pageRef($0, userChannelPage) }
        let artists: [YTRef] = linkedArtists.isEmpty
            ? strapline.map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != separator.trimmingCharacters(in: .whitespacesAndNewlines) }
                .map { YTRef($0) }
            : linkedArtists
        let year = subtitle.lazy.compactMap { run -> Int? in
            let t = runText(run).trimmingCharacters(in: .whitespacesAndNewlines)
            return matches(yearRegex, t) ? Int(t) : nil
        }.first
        var thumbs = thumbnails(at(header, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        if thumbs.isEmpty {
            thumbs = thumbnails(at(header, "thumbnail", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"))
        }
        let second = runs(at(header, "secondSubtitle"))
        let counts = (second + subtitle).lazy.compactMap { count(of: runText($0)) }.first
        let hint: Hint = albumPage ? .song : .none
        let tracks: [YTSong] = arr(at(shelf, "contents")).compactMap { entry in
            if case .song(let s)? = item(entry, hint: hint) { return s }
            return nil
        }
        var playlistId: String? = str(at(shelf, "playlistId"))
        if playlistId == nil {
            playlistId = listEveryEntryPointsInto(json, key: "watchEndpoint")
        }
        if playlistId == nil {
            playlistId = listEveryEntryPointsInto(json, key: "watchPlaylistEndpoint")
        }
        if playlistId == nil, let canonical = str(at(json, "microformat", "microformatDataRenderer", "urlCanonical")),
           let range = canonical.range(of: "list=") {
            let rest = canonical[range.upperBound...]
            let list = String(rest.prefix { $0 != "&" })
            if !list.isEmpty { playlistId = list }
        }
        let description = text(at(header, "description", "musicDescriptionShelfRenderer", "description"))?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? text(at(header, "description"))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return YTCollection(
            title: title ?? "", subtitle: line(subtitle), secondSubtitle: line(second),
            description: description, artists: artists, year: year, thumbnails: thumbs, tracks: tracks,
            playlistId: playlistId, trackCount: counts, continuation: shelf.flatMap { continuationOf($0) },
            isAlbum: albumPage,
            // Only the listener's own playlists come wrapped in the header that offers to edit them.
            editable: !albumPage && findFirst(json, "musicEditablePlaylistDetailHeaderRenderer") != nil)
    }

    /// The list nearly every entry on the page plays from.
    ///
    /// The Android parser reads the shelf's own `playlistId`; when the answer omits it, every
    /// track still carries the list in its watch endpoint, and the page's list is the one that
    /// repeats — an album's `OLAK5uy_…` comes back once per track, while each track also offers
    /// its own radio (`RDAMVM…`) exactly once. Taking the first one found would be a coin toss:
    /// Swift's dictionaries have no order, so "first" differs from launch to launch and an album
    /// sometimes queued its radio instead of itself.
    private static func listEveryEntryPointsInto(_ json: Any?, key: String) -> String? {
        var seen: [String: Int] = [:]
        for endpoint in findAll(json, key) {
            guard let id = str(at(endpoint, "playlistId")), !id.isEmpty else { continue }
            seen[id, default: 0] += 1
        }
        // Most entries wins; the id that sorts first settles a tie, so the answer is always the same.
        return seen.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key
    }

    /// The id of a playlist just made in the account; nil when the answer has none.
    public static func createdPlaylist(_ json: Any?) -> String? {
        guard let id = str(at(json, "playlistId")), !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return id
    }

    /// Whether the account took a playlist's changes.
    public static func edited(_ json: Any?) -> Bool {
        str(at(json, "status")) == "STATUS_SUCCEEDED"
    }

    public static func songsContinuation(_ json: Any?) -> YTPage<YTSong> {
        let (entries, continuation) = continuationEntries(json)
        let songs: [YTSong] = entries.compactMap { entry in
            if case .song(let s)? = item(entry, hint: .song) { return s }
            return nil
        }
        return YTPage(items: songs, continuation: continuation)
    }

    // MARK: - Artists

    public static func artist(_ json: Any?) -> YTArtistPage? {
        let header = findFirst(json, "musicImmersiveHeaderRenderer")
            ?? findFirst(json, "musicVisualHeaderRenderer")
            ?? findFirst(json, "musicResponsiveHeaderRenderer")
            ?? renderer(at(json, "header"))?.1
        guard let name = text(at(header, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        var thumbs = thumbnails(at(header, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        if thumbs.isEmpty {
            thumbs = thumbnails(at(header, "foregroundThumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"))
        }
        let (blocks, _, _) = sectionBlocks(json)
        let shelves = shelves(blocks)
        var songs: [YTSong] = []
        var songsPlaylist: String?
        var albums: [YTAlbum] = []
        var singles: [YTAlbum] = []
        var videos: [YTSong] = []
        var playlists: [YTPlaylist] = []
        var related: [YTArtist] = []
        var carouselSongs: [YTSong] = []
        for block in blocks {
            guard let (kind, r) = renderer(block) else { continue }
            if kind == "musicShelfRenderer" && songs.isEmpty {
                songs = arr(at(r, "contents")).compactMap { entry in
                    if case .song(let s)? = item(entry, hint: .song) { return s }
                    return nil
                }
                let id = str(at(r, "bottomEndpoint", "browseEndpoint", "browseId"))
                    ?? runs(at(r, "title")).lazy.compactMap { str(at($0, "navigationEndpoint", "browseEndpoint", "browseId")) }.first
                if let id, id.hasPrefix("VL") { songsPlaylist = String(id.dropFirst(2)) }
                continue
            }
            guard let s = shelf(block) else { continue }
            let lower = s.title.lowercased()
            for i in s.items {
                switch i {
                case .album(let a):
                    if lower.contains("single") || a.type == "Single" || a.type == "EP" { singles.append(a) } else { albums.append(a) }
                case .song(let song):
                    if song.kind == .song { carouselSongs.append(song) } else if song.kind != .episode { videos.append(song) }
                case .artist(let a): related.append(a)
                case .playlist(let p): playlists.append(p)
                default: break
                }
            }
        }
        if songs.isEmpty { songs = carouselSongs }
        return YTArtistPage(
            name: name,
            description: text(at(header, "description"))?.trimmingCharacters(in: .whitespacesAndNewlines),
            subscribers: text(at(header, "subscriptionButton", "subscribeButtonRenderer", "subscriberCountText"))?.trimmingCharacters(in: .whitespacesAndNewlines),
            monthlyAudience: text(at(header, "monthlyListenerCount"))?.trimmingCharacters(in: .whitespacesAndNewlines),
            thumbnails: thumbs, shelves: shelves, songs: songs, songsPlaylistId: songsPlaylist,
            albums: albums, singles: singles, videos: videos, playlists: playlists, related: related,
            radio: watchTarget(at(header, "startRadioButton", "buttonRenderer", "navigationEndpoint")),
            shuffle: watchTarget(at(header, "playButton", "buttonRenderer", "navigationEndpoint")))
    }

    // MARK: - The watch-next list

    public static func upNext(_ json: Any?) -> YTUpNext {
        let panel = findFirst(json, "playlistPanelRenderer")
        let songs: [YTSong] = arr(at(panel, "contents")).compactMap { entry in
            if case .song(let s)? = item(entry) { return s }
            return nil
        }
        // The tabs beside the queue: Up next, Lyrics, Related. Lyrics and Related are pages of their own.
        let tabs: [YTDestination] = arr(at(findFirst(json, "watchNextTabbedResultsRenderer"), "tabs")).compactMap { tab in
            at(tab, "tabRenderer", "endpoint", "browseEndpoint").flatMap { destination($0) }
        }
        return YTUpNext(
            songs: songs,
            continuation: panel.flatMap { continuationOf($0) },
            lyrics: tabs.first { $0.browseId.hasPrefix("MPLY") },
            related: tabs.first { $0.browseId.hasPrefix("MPTR") })
    }

    /// The song each music video in a queue's answer stands for, where YouTube Music pairs them.
    public static func songVersions(_ json: Any?) -> [String: YTSong] {
        var out: [String: YTSong] = [:]
        for wrapper in findAll(json, "playlistPanelVideoWrapperRenderer") {
            var halves: [Any] = []
            if let primary = at(wrapper, "primaryRenderer") { halves.append(primary) }
            for counterpart in arr(at(wrapper, "counterpart")) {
                if let r = at(counterpart, "counterpartRenderer") { halves.append(r) }
            }
            let songs = halves.compactMap { entry -> YTSong? in
                if case .song(let s)? = item(entry) { return s }
                return nil
            }
            guard let song = songs.first(where: { $0.kind == .song }) else { continue }
            for video in songs where video.kind == .musicVideo || video.kind == .video {
                if out[video.videoId] == nil { out[video.videoId] = song }
            }
        }
        return out
    }

    public static func upNextContinuation(_ json: Any?) -> YTPage<YTSong> {
        let (entries, continuation) = continuationEntries(json)
        let songs: [YTSong] = entries.compactMap { entry in
            if case .song(let s)? = item(entry) { return s }
            return nil
        }
        return YTPage(items: songs, continuation: continuation)
    }

    public static func lyrics(_ json: Any?) -> YTLyrics? {
        guard let shelf = findFirst(json, "musicDescriptionShelfRenderer") else { return nil }
        guard let body = text(at(shelf, "description"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let footer = text(at(shelf, "footer"))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return YTLyrics(text: body, source: footer)
    }

    // MARK: - The account (signed in)

    /// A library tab: a grid of playlists or albums, or a list of artists or songs.
    public static func library(_ json: Any?) -> YTPage<YTItem> {
        if let grid = findFirst(json, "gridRenderer") {
            return YTPage(items: arr(at(grid, "items")).compactMap { item($0) }, continuation: continuationOf(grid))
        }
        let shelf = findFirst(json, "musicShelfRenderer") ?? findFirst(json, "musicPlaylistShelfRenderer")
        return YTPage(items: arr(at(shelf, "contents")).compactMap { item($0) }, continuation: shelf.flatMap { continuationOf($0) })
    }

    public static func libraryContinuation(_ json: Any?) -> YTPage<YTItem> {
        let (entries, continuation) = continuationEntries(json)
        return YTPage(items: entries.compactMap { item($0) }, continuation: continuation)
    }

    public static func history(_ json: Any?) -> [YTHistoryItem] {
        let (blocks, _, _) = sectionBlocks(json)
        var out: [YTHistoryItem] = []
        for block in blocks {
            guard let (name, r) = renderer(block), name == "musicShelfRenderer" else { continue }
            let period = text(at(r, "title"))?.trimmingCharacters(in: .whitespacesAndNewlines)
            for entry in arr(at(r, "contents")) {
                if case .song(let s)? = item(entry, hint: .song) { out.append(YTHistoryItem(song: s, period: period)) }
            }
        }
        return out
    }

    public static func account(_ json: Any?) -> YTAccount? {
        guard let header = findFirst(json, "activeAccountHeaderRenderer") else { return nil }
        guard let name = text(at(header, "accountName"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return YTAccount(name: name, handle: text(at(header, "channelHandle"))?.trimmingCharacters(in: .whitespacesAndNewlines),
                         photo: thumbnails(at(header, "accountPhoto", "thumbnails")))
    }

    // MARK: - Shared pieces

    /// The blocks of a page's main section list, how to load more of them, and the list itself.
    private static func sectionBlocks(_ json: Any?) -> ([Any], YTContinuation?, Any?) {
        if let c = at(json, "continuationContents", "sectionListContinuation") {
            return (arr(at(c, "contents")), continuationOf(c), c)
        }
        let tabs = arr(at(json, "contents", "singleColumnBrowseResultsRenderer", "tabs"))
        let section = tabs.lazy.compactMap { at($0, "tabRenderer", "content", "sectionListRenderer") }.first
            ?? at(json, "contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer")
            ?? findFirst(json, "sectionListRenderer")
        return (arr(at(section, "contents")), section.flatMap { continuationOf($0) }, section)
    }

    /// The entries of a continuation answer, in either of the catalogue's two styles.
    private static func continuationEntries(_ json: Any?) -> ([Any], YTContinuation?) {
        if let raw = at(json, "continuationContents"), let (_, c) = renderer(raw) {
            var entries = arr(at(c, "contents"))
            if entries.isEmpty { entries = arr(at(c, "items")) }
            return (entries, continuationOf(c))
        }
        let appended = arr(at(json, "onResponseReceivedActions")).flatMap { arr(at($0, "appendContinuationItemsAction", "continuationItems")) }
        return (appended, trailingContinuation(appended))
    }

    /// How to continue a list: the older `continuations` field, or a trailing continuation item.
    public static func continuationOf(_ list: Any?) -> YTContinuation? {
        for c in arr(at(list, "continuations")) {
            let data = at(c, "nextContinuationData") ?? at(c, "nextRadioContinuationData")
            if let token = str(at(data, "continuation")) { return YTContinuation(token, inBody: false) }
        }
        var entries = arr(at(list, "contents"))
        if entries.isEmpty { entries = arr(at(list, "items")) }
        return trailingContinuation(entries)
    }

    private static func trailingContinuation(_ entries: [Any]) -> YTContinuation? {
        guard let token = str(at(entries.last, "continuationItemRenderer", "continuationEndpoint", "continuationCommand", "token")) else { return nil }
        return YTContinuation(token, inBody: true)
    }

    public static func thumbnails(_ e: Any?) -> [YTThumbnail] {
        let list: [YTThumbnail] = arr(e).compactMap { t in
            guard let url = str(at(t, "url")), url.hasPrefix("https://") else { return nil }
            return YTThumbnail(url: url, width: Int(long(at(t, "width")) ?? 0), height: Int(long(at(t, "height")) ?? 0))
        }
        return list.sorted { $0.width < $1.width }
    }

    private static func destination(_ browse: Any?) -> YTDestination? {
        guard let id = str(at(browse, "browseId")) else { return nil }
        return YTDestination(id, str(at(browse, "params")))
    }

    private static func watchTarget(_ endpoint: Any?) -> YTWatchTarget? {
        guard let watch = at(endpoint, "watchEndpoint") ?? at(endpoint, "watchPlaylistEndpoint") else { return nil }
        let target = YTWatchTarget(videoId: str(at(watch, "videoId")), playlistId: str(at(watch, "playlistId")), params: str(at(watch, "params")))
        return (target.videoId != nil || target.playlistId != nil) ? target : nil
    }

    /// The detail line as the service writes it.
    private static func line(_ runs: [[String: Any]]) -> String? {
        let joined = runs.map { runText($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    private static func playsIn(_ runs: [[String: Any]]) -> String? {
        runs.map { runText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.hasSuffix(" plays") || $0.hasSuffix(" views") }
    }

    /// The artists named in a detail line: linked artist runs, else the plain words before the album.
    private static func artistsIn(_ runs: [[String: Any]], _ label: String?) -> [YTRef] {
        let linked = runs.compactMap { pageRef($0, artistPage) ?? pageRef($0, userChannelPage) }
        if !linked.isEmpty { return linked }
        guard let first = plainParts(runs, label).first, !isNotAName(first) else { return [] }
        return [YTRef(first)]
    }

    /// The detail line split at its separators, without the type label.
    private static func plainParts(_ runs: [[String: Any]], _ label: String?) -> [String] {
        var parts: [String] = []
        var current = ""
        let sep = separator.trimmingCharacters(in: .whitespacesAndNewlines)
        for run in runs {
            let text = runText(run)
            if text.trimmingCharacters(in: .whitespacesAndNewlines) == sep {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { parts.append(trimmed) }
                current = ""
            } else {
                current += text
            }
        }
        let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { parts.append(trimmed) }
        if let label, parts.first == label { return Array(parts.dropFirst()) }
        return parts
    }

    private static func pageRef(_ run: [String: Any], _ pageType: String) -> YTRef? {
        guard let browse = at(run, "navigationEndpoint", "browseEndpoint") else { return nil }
        guard pageTypeOf(browse) == pageType else { return nil }
        let name = runText(run).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return YTRef(name, str(at(browse, "browseId")))
    }

    /// The kind of page a link opens: as the link says, or, when it doesn't, as its id shows.
    private static func pageTypeOf(_ browse: Any?) -> String? {
        if let page = str(at(browse, "browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType")) {
            return page
        }
        guard let id = str(at(browse, "browseId")) else { return nil }
        if id.hasPrefix("MPRE") { return albumPage }
        if id.hasPrefix("UC") || id.hasPrefix("MPLAUC") { return artistPage }
        return nil
    }

    /// A song's artists and album: linked in its detail line, else from the row's own menu
    /// (Go to album, Go to artist), which links them when the line only names them.
    private static func songPages(_ r: [String: Any], _ runs: [[String: Any]], _ label: String?) -> ([YTRef], YTRef?) {
        let artists = artistsIn(runs, label)
        let album = runs.lazy.compactMap { pageRef($0, albumPage) }.first
        if let album, artists.allSatisfy({ $0.browseId != nil }) { return (artists, album) }
        let menu: [(String, String)] = arr(at(r, "menu", "menuRenderer", "items")).compactMap { item in
            guard let browse = at(item, "menuNavigationItemRenderer", "navigationEndpoint", "browseEndpoint") else { return nil }
            guard let id = str(at(browse, "browseId")) else { return nil }
            guard let pageType = pageTypeOf(browse) else { return nil }
            return (pageType, id)
        }
        let menuAlbum = menu.first { $0.0 == albumPage }?.1
        let albumName = plainParts(runs, label).dropFirst().first.flatMap { isNotAName($0) ? nil : $0 }
        var menuArtists: [String] = []
        for (type, id) in menu where type == artistPage {
            if !menuArtists.contains(id) { menuArtists.append(id) }
        }
        let single: YTRef? = artists.count == 1 ? artists[0] : nil
        let singleUnlinked = single.flatMap { $0.browseId == nil && !namesSeveral($0.name) ? $0 : nil }
        let finalArtists: [YTRef]
        if let singleUnlinked, menuArtists.count == 1 {
            finalArtists = [YTRef(singleUnlinked.name, menuArtists[0])]
        } else {
            finalArtists = artists
        }
        let finalAlbum: YTRef?
        if let album { finalAlbum = album }
        else if let menuAlbum, let albumName { finalAlbum = YTRef(albumName, menuAlbum) }
        else { finalAlbum = nil }
        return (finalArtists, finalAlbum)
    }

    private static func isNotAName(_ text: String) -> Bool {
        matches(durationRegex, text) || matches(yearRegex, text) || text.hasSuffix(" views") || text.hasSuffix(" plays")
    }

    /// "A & B", "A, B", "A x B", "A feat. B": a line naming more than one artist.
    private static func namesSeveral(_ text: String) -> Bool {
        severalRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func isExplicit(_ r: [String: Any]) -> Bool {
        let badges = arr(at(r, "badges")) + arr(at(r, "subtitleBadges")) + arr(at(r, "subtitleBadge"))
        return badges.contains { str(at($0, "musicInlineBadgeRenderer", "icon", "iconType")) == "MUSIC_EXPLICIT_BADGE" }
    }

    public static func kindOf(_ videoType: String?, _ label: String?, _ hint: Hint) -> YTMediaKind {
        switch videoType {
        case "MUSIC_VIDEO_TYPE_ATV", "MUSIC_VIDEO_TYPE_PRIVATELY_OWNED_TRACK": return .song
        case "MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC": return .musicVideo
        case "MUSIC_VIDEO_TYPE_UGC": return .video
        case "MUSIC_VIDEO_TYPE_PODCAST_EPISODE": return .episode
        default:
            switch label {
            case "Song": return .song
            case "Video": return .video
            case "Episode": return .episode
            default:
                switch hint {
                case .video: return .video
                case .episode: return .episode
                default: return .song
                }
            }
        }
    }

    private static func hintForTitle(_ title: String?) -> Hint {
        guard let t = title?.lowercased() else { return .none }
        if t.contains("song") { return .song }
        if t.contains("video") { return .video }
        if t.contains("album") || t.contains("single") { return .album }
        if t.contains("artist") { return .artist }
        if t.contains("playlist") { return .playlist }
        if t.contains("episode") { return .episode }
        return .none
    }

    public static func identity(_ item: YTItem) -> String {
        switch item {
        case .song(let s): return "s:\(s.videoId)"
        case .album(let a): return "a:\(a.browseId)"
        case .artist(let a): return "r:\(a.browseId)"
        case .playlist(let p): return "p:\(p.playlistId)"
        case .podcast(let p): return "c:\(p.browseId)"
        case .link(let l): return "l:\(l.destination.browseId):\(l.destination.params ?? "null")"
        }
    }

    /// "3:45", "1:02:03" → milliseconds.
    public static func parseDuration(_ text: String) -> Int64? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (2...3).contains(parts.count) else { return nil }
        var numbers: [Int64] = []
        for part in parts {
            guard let n = Int64(part) else { return nil }
            numbers.append(n)
        }
        let seconds = numbers.reduce(Int64(0)) { acc, n in acc * 60 + n }
        return seconds * 1000
    }

    private static func count(of text: String) -> Int? {
        let ns = text as NSString
        guard let match = countRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let raw = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
        return Int(raw)
    }
}
