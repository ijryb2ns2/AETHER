// MiniPlayerView.swift — AETHER (iOS)
// Bottom control strip with no bright glass outline; tap metadata to open Now Playing.
// Works on both widths: on iPhone it sits above the bottom glass tab bar.
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct MiniPlayerView: View {
    @EnvironmentObject var player: FakePlayer
    var onTap: () -> Void = {}
    var bottomPadding: CGFloat = 12

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    cover
                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.currentTrack.title.uppercased())
                            .font(AETHERFont.titleSmall(11))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(player.currentTrack.artistLine)
                            .font(AETHERFont.meta(11))
                            .foregroundStyle(Ink.grey)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            playbackButton("backward.fill", label: "Previous track") { player.previous() }
            playbackButton(player.isPlaying ? "pause.fill" : "play.fill",
                           label: player.isPlaying ? "Pause" : "Play") { player.toggle() }
            playbackButton("forward.fill", label: "Next track") { player.next() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        // Use a subtle black tint without a colored glass rim, so the strip
        // blends into artwork instead of looking like a separate grey card.
        .background(Ink.black.opacity(0.58), in: Capsule())
        .padding(.horizontal, Ink.edgePadding)
        .padding(.bottom, bottomPadding)
    }

    private func playbackButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 32, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var cover: some View {
        let artwork = player.currentTrack.artwork.url(px: 200) ?? "statue-hera"
        return Group {
            if let url = URL(string: artwork), url.scheme == "https" || url.scheme == "file" {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Ink.coal }
            } else if let image = UIImage(named: artwork) {
                Image(uiImage: image).resizable().scaledToFill()
            } else { Ink.coal }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
    }
}
