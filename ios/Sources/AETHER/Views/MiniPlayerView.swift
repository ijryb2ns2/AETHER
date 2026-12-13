// MiniPlayerView.swift — AETHER (iOS)
// Bottom glass pill. Tap opens Now Playing. GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct MiniPlayerView: View {
    @EnvironmentObject var player: FakePlayer
    var onTap: () -> Void = {}

    var body: some View {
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
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glass(cornerRadius: 28)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Ink.edgePadding)
        .padding(.bottom, 12)
    }

    private var cover: some View {
        Group {
            if let img = UIImage(named: player.currentTrack.artwork.url(px: 200) ?? "statue-hera") {
                Image(uiImage: img).resizable().scaledToFill()
            } else { Ink.coal }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
    }
}
