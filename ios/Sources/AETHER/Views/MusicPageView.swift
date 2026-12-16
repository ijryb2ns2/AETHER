// MusicPageView.swift — AETHER (iOS)
// The page layer: whichever album, playlist or artist page is on top of the router's
// stack covers the room it was opened from, and the parts every page shares — the
// back bar, the action capsule, a song row, a shelf tile — live here.
// GPL-3.0 — AETHER.

import SwiftUI

/// The stack of open pages, drawn over the room below.
struct MusicPageView: View {
    @EnvironmentObject private var router: MusicRouter
    @AppStorage("aether.settings.reduceMotion") private var reduceMotion = false
    var onOpenNowPlaying: () -> Void = {}

    var body: some View {
        ZStack {
            Ink.black.ignoresSafeArea()
            if let page = router.top {
                Group {
                    switch page {
                    case .album, .playlist:
                        CollectionPageView(page: page, onOpenNowPlaying: onOpenNowPlaying)
                    case .artist(let browseId):
                        ArtistPageView(browseId: browseId, onOpenNowPlaying: onOpenNowPlaying)
                    }
                }
                // A pushed page is the new page, not the old one with new words in it.
                .id(page.id)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        // Settings → Feel → Reduce motion: pages arrive, they do not travel.
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: router.stack)
    }
}

// MARK: - Parts every page shares

/// Back, and the spaced capitals naming what the page is.
struct PageHeaderBar: View {
    let kind: String
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Ink.coal.opacity(0.85), in: Circle())
                    .overlay(Circle().stroke(Ink.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Strapline(text: kind)
            Spacer(minLength: 0)
        }
    }
}

/// One action on a page: Play, Shuffle — the same glass, filled or not.
struct PageActionButton: View {
    let title: String
    let icon: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title.uppercased()).font(AETHERFont.label(10)).tracking(1.3)
            }
            .foregroundStyle(prominent ? Ink.black : .white)
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background {
                if prominent {
                    Capsule().fill(.white)
                } else {
                    Capsule().fill(Ink.coal.opacity(0.6))
                        .overlay(Capsule().stroke(Ink.edge, lineWidth: 1))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// One song on a page: its place, its art, its name, its length, and Keep.
struct PageTrackRow: View {
    let index: Int
    let video: YouTubePlaylistVideo
    let isCurrent: Bool
    let isFavorite: Bool
    let onPlay: () -> Void
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("\(index)")
                .font(AETHERFont.micro(9))
                .foregroundStyle(isCurrent ? Ink.signal : Ink.dim)
                .frame(width: 22, alignment: .trailing)

            Button(action: onPlay) {
                HStack(spacing: 12) {
                    AsyncImage(url: video.artworkURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 7).fill(Ink.coal)
                            .overlay(Image(systemName: "music.note").foregroundStyle(Ink.dim))
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.title)
                            .font(AETHERFont.body(15))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(video.channelTitle)
                            .font(AETHERFont.meta(11))
                            .foregroundStyle(Ink.grey)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if isCurrent {
                        Image(systemName: "waveform").foregroundStyle(Ink.signal)
                    }
                    Text(Self.time(video.playableTrack.durationMs))
                        .font(AETHERFont.micro(9))
                        .foregroundStyle(Ink.dim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(video.title)
            .accessibilityHint("Plays this song from here")

            Button(action: onFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 15))
                    .foregroundStyle(isFavorite ? Ink.signal : Ink.grey)
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .padding(.leading, 6)
        .padding(.trailing, 2)
        .padding(.vertical, 4)
        .background(isCurrent ? Ink.coal : .clear, in: RoundedRectangle(cornerRadius: 12))
    }

    static func time(_ ms: Int64?) -> String {
        guard let ms else { return "--:--" }
        let s = Int(ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// A shelf tile: the cover, what it is called, and what it is.
struct ShelfTile: View {
    let item: YouTubeMusicHomeItem
    var width: CGFloat = 132
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                AsyncImage(url: item.artworkURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    RoundedRectangle(cornerRadius: 10).fill(Ink.coal)
                        .overlay(Image(systemName: item.kind == .video ? "music.note" : "square.stack")
                            .foregroundStyle(Ink.dim))
                }
                .frame(width: width, height: width)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(item.title)
                    .font(AETHERFont.titleSmall(11))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.subtitle)
                    .font(AETHERFont.meta(10))
                    .foregroundStyle(Ink.grey)
                    .lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title), \(item.subtitle)")
    }
}

/// The name of a group of songs on a page.
struct PageSectionTitle: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Strapline(text: text)
            Rectangle().fill(Ink.hairline).frame(height: 1)
        }
    }
}
