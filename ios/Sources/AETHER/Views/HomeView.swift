// HomeView.swift — AETHER (iOS) — "Listen"
// Fake-data home: halftone statue backdrop, fake sections. One layout for
// iPhone and iPad, decided by available width (AETHERCore.GridLayout).
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var player: FakePlayer
    var onOpenNowPlaying: () -> Void = {}
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 100

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 500
            let contentWidth = Double(geo.size.width - Ink.edgePadding * 2)
            ZStack {
                StatuePrint(asset: "statue-hera")
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 22 : 28) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Listen")
                                    .font(AETHERFont.monument(compact ? 54 : 64))
                                    .foregroundStyle(.white)
                                ElegantClock()
                            }
                            Spacer()
                            if showsSidebarToggle {
                                SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                            }
                        }
                        .padding(.top, compact ? 12 : 24)
                        Strapline(text: "A music sanctuary")
                        section(title: "Quick picks") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 16) {
                                    ForEach(FakeLibrary.tracks.prefix(6)) { track in
                                        Button { player.play(track: track); onOpenNowPlaying() } label: {
                                            VStack(alignment: .leading, spacing: 8) {
                                                cover(asset: track.artwork.url(px: 600) ?? "statue-hera", size: compact ? 128 : 140)
                                                Text(track.title.uppercased())
                                                    .font(AETHERFont.titleSmall(11))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(track.artistLine)
                                                    .font(AETHERFont.meta(12))
                                                    .foregroundStyle(Ink.grey)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: compact ? 128 : 140, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        section(title: "Albums") {
                            LazyVGrid(columns: gridColumns(contentWidth: contentWidth), spacing: 16) {
                                ForEach(FakeLibrary.albums) { album in
                                    VStack(alignment: .leading, spacing: 8) {
                                        gridCover(asset: album.asset)
                                        Text(album.title.uppercased())
                                            .font(AETHERFont.titleSmall(11))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(album.artist)
                                            .font(AETHERFont.meta(12))
                                            .foregroundStyle(Ink.grey)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        Strapline(text: "Fake data — no audio yet")
                            .padding(.bottom, bottomClearance)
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

    /// Album cover that fills whatever column width the grid gives it (square,
    /// as a cover is), so 2 columns on iPhone and 3–4 on iPad both look whole.
    private func gridCover(asset: String) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = UIImage(named: asset) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Ink.coal
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline, lineWidth: 1))
    }

    private func gridColumns(contentWidth: Double) -> [GridItem] {
        let n = GridLayout.albumColumns(width: contentWidth)
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: max(1, n))
    }
}
