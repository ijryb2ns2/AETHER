// LibraryView.swift — AETHER (iOS)
// Fake-data music library: track rows. Tap plays (fake) and opens Now Playing.
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct LibraryView: View {
    @EnvironmentObject var player: FakePlayer
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Ink.black
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .center) {
                            Text("Library")
                                .font(AETHERFont.monument(64))
                                .foregroundStyle(.white)
                            Spacer()
                            SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                        }
                        .padding(.top, 24)
                        Strapline(text: "\(FakeLibrary.tracks.count) songs — fake data")
                        LazyVGrid(columns: gridColumns(width: geo.size.width), spacing: 8) {
                            ForEach(FakeLibrary.tracks) { track in
                                Button {
                                    player.play(track: track)
                                    onOpenNowPlaying()
                                } label: {
                                    HStack(spacing: 12) {
                                        cover(asset: track.artwork.url(px: 200) ?? "statue-hera")
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(AETHERFont.body(15))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(track.artistLine)
                                                .font(AETHERFont.meta(12))
                                                .foregroundStyle(Ink.grey)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(timeString(track.durationMs))
                                            .font(AETHERFont.micro(9))
                                            .foregroundStyle(Ink.dim)
                                        if player.currentTrack.id == track.id && player.isPlaying {
                                            Image(systemName: "waveform")
                                                .foregroundStyle(Ink.signal)
                                        }
                                    }
                                    .padding(8)
                                    .background(player.currentTrack.id == track.id ? Ink.coal : .clear,
                                                in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 100)
                    }
                    .padding(.horizontal, Ink.edgePadding)
                }
            }
        }
        .background(Ink.black)
    }

    private func cover(asset: String) -> some View {
        Group {
            if let img = UIImage(named: asset) {
                Image(uiImage: img).resizable().scaledToFill()
            } else { Ink.coal }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func gridColumns(width: CGFloat) -> [GridItem] {
        // Library rows stay single-column until very wide, then two columns.
        width >= 900 ? [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                     : [GridItem(.flexible(), spacing: 8)]
    }

    private func timeString(_ ms: Int64?) -> String {
        guard let ms else { return "--:--" }
        let s = Int(ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
