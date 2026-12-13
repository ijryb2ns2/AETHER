// HomeView.swift — AETHER (iOS) — "Listen"
// Fake-data home: halftone statue backdrop, fake sections. GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var player: FakePlayer
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            ZStack {
                StatuePrint(asset: "statue-hera")
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Listen")
                                    .font(AETHERFont.monument(64))
                                    .foregroundStyle(.white)
                                ElegantClock()
                            }
                            Spacer()
                            SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                        }
                        .padding(.top, 24)
                        Strapline(text: "A music sanctuary")
                        section(title: "Quick picks") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 16) {
                                    ForEach(FakeLibrary.tracks.prefix(6)) { track in
                                        Button { player.play(track: track); onOpenNowPlaying() } label: {
                                            VStack(alignment: .leading, spacing: 8) {
                                                cover(asset: track.artwork.url(px: 600) ?? "statue-hera", size: 140)
                                                Text(track.title.uppercased())
                                                    .font(AETHERFont.titleSmall(11))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(track.artistLine)
                                                    .font(AETHERFont.meta(12))
                                                    .foregroundStyle(Ink.grey)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        section(title: "Albums") {
                            LazyVGrid(columns: gridColumns(width: geo.size.width), spacing: 16) {
                                ForEach(FakeLibrary.albums) { album in
                                    VStack(alignment: .leading, spacing: 8) {
                                        cover(asset: album.asset, size: 160)
                                        Text(album.title.uppercased())
                                            .font(AETHERFont.titleSmall(11))
                                            .foregroundStyle(.white)
                                        Text(album.artist)
                                            .font(AETHERFont.meta(12))
                                            .foregroundStyle(Ink.grey)
                                    }
                                }
                            }
                        }
                        Strapline(text: "Fake data — no audio yet")
                            .padding(.bottom, 100)
                    }
                    .padding(.horizontal, Ink.edgePadding)
                }
            }
        }
        .background(Ink.black)
    }

    private func section(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(AETHERFont.display(24))
                .foregroundStyle(.white)
            content()
        }
    }

    private func cover(asset: String, size: CGFloat) -> some View {
        Group {
            if let img = UIImage(named: asset) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Ink.coal
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline, lineWidth: 1))
    }

    private func gridColumns(width: CGFloat) -> [GridItem] {
        let n = GridLayout.columns(width: Double(width))
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: max(1, n))
    }
}
