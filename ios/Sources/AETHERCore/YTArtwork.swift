// YTArtwork.swift — AETHERCore
// Port of ytmusic/.../Artwork.kt and Mapping.kt's `toArtwork` rules: the address to draw
// these images at `sizePx` wide — the smallest big enough, else the largest, asked bigger
// where the image host resizes on request (album and artist art). Video stills
// (i.ytimg.com) come in fixed sizes and are used as they are.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

extension Array where Element == YTThumbnail {
    /// The address to draw these images at `sizePx` wide (Artwork.kt `urlFor`).
    public func urlFor(_ sizePx: Int) -> String? {
        guard let pick = first(where: { $0.width >= sizePx }) ?? last else { return nil }
        if pick.width >= sizePx { return pick.url }
        guard let host = pick.url.components(separatedBy: "://").dropFirst().first?.components(separatedBy: "/").first,
              host.hasSuffix("googleusercontent.com") || host.hasSuffix("ggpht.com") else { return pick.url }
        if let range = pick.url.range(of: #"=w\d+-h\d+"#, options: .regularExpression) {
            let height = (pick.width > 0 && pick.height > 0) ? sizePx * pick.height / pick.width : sizePx
            return pick.url.replacingCharacters(in: range, with: "=w\(sizePx)-h\(height)")
        }
        if let range = pick.url.range(of: #"=s\d+"#, options: .regularExpression) {
            return pick.url.replacingCharacters(in: range, with: "=s\(sizePx)")
        }
        return pick.url
    }

    /// The service's images plus the sizes its hosts make on request (Mapping.kt `toArtwork`).
    public func toArtwork() -> Artwork {
        if isEmpty { return .none }
        let given = map { ArtworkSize(url: $0.url, width: $0.width, height: $0.height) }
        guard let largest = last else { return Artwork(sizes: given) }
        let host = largest.url.components(separatedBy: "://").dropFirst().first?.components(separatedBy: "/").first ?? ""
        guard host.hasSuffix("googleusercontent.com") || host.hasSuffix("ggpht.com") else {
            return Artwork(sizes: given)
        }
        var made: [ArtworkSize] = []
        for px in [226, 544, 1080, 1440] {
            guard let url = urlFor(px) else { continue }
            let height = (largest.width > 0 && largest.height > 0) ? px * largest.height / largest.width : px
            made.append(ArtworkSize(url: url, width: px, height: height))
        }
        var seen = Set<Int>()
        let all = (given + made).sorted { $0.width < $1.width }.filter { seen.insert($0.width).inserted }
        return Artwork(sizes: all)
    }
}
