// SongCardSheet.swift — AETHER (iOS)
// Android's "metal you can send": a song engraved on a card, rendered here at story size and
// handed to the share sheet as an image. Black card, halftone, the three typefaces — the
// cover is not fetched, so the card is the same with no network.
// GPL-3.0 — AETHER.

import SwiftUI

struct SongCardSheet: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?

    private static let cardWidth: CGFloat = 1080
    private static let cardHeight: CGFloat = 1350

    var body: some View {
        VStack(spacing: 20) {
            Strapline(text: "A card to send")
            SongCard(track: track)
                .aspectRatio(Self.cardWidth / Self.cardHeight, contentMode: .fit)
                .frame(maxWidth: 340)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline, lineWidth: 1))

            if let image {
                ShareLink(item: Image(uiImage: image),
                          preview: SharePreview(track.title, image: Image(uiImage: image))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(AETHERFont.label(10)).tracking(1.3)
                        .foregroundStyle(Ink.black)
                        .padding(.horizontal, 18).frame(height: 40)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                ProgressView().tint(.white)
            }

            Button("Done") { dismiss() }
                .font(AETHERFont.meta(13))
                .foregroundStyle(Ink.grey)
                .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(Ink.black.ignoresSafeArea())
        .task { render() }
    }

    /// Drawn at the card's own size, so the shared image is sharp whatever the screen is.
    @MainActor
    private func render() {
        guard image == nil else { return }
        let card = SongCard(track: track)
            .frame(width: Self.cardWidth, height: Self.cardHeight)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        image = renderer.uiImage
    }
}

/// The card itself: black stock, halftone dots, the song's name in the serif, the mark above.
struct SongCard: View {
    let track: Track

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / 1080
            ZStack {
                Ink.black
                HalftoneView(spacing: 9 * unit)
                    .opacity(0.35)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("AETHER")
                            .font(.custom(AETHERFont.script, size: 64 * unit))
                            .foregroundStyle(.white)
                        Spacer()
                        Rectangle()
                            .fill(Ink.signal)
                            .frame(width: 3 * unit, height: 54 * unit)
                    }

                    Spacer(minLength: 0)

                    Text(track.title)
                        .font(.custom(AETHERFont.serif, size: 84 * unit))
                        .foregroundStyle(.white)
                        .lineLimit(4)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(track.artistLine.uppercased())
                        .font(.custom(AETHERFont.sans, size: 26 * unit).weight(.semibold))
                        .tracking(4 * unit)
                        .foregroundStyle(Ink.grey)
                        .padding(.top, 18 * unit)
                        .lineLimit(2)

                    if let album = track.album?.title, !album.isEmpty {
                        Text(album)
                            .font(.custom(AETHERFont.serifItalic, size: 34 * unit))
                            .foregroundStyle(Ink.dim)
                            .padding(.top, 8 * unit)
                            .lineLimit(1)
                    }

                    Rectangle()
                        .fill(Ink.hairline)
                        .frame(height: 1)
                        .padding(.vertical, 28 * unit)

                    HStack {
                        Text(Self.length(track.durationMs))
                            .font(.custom(AETHERFont.mono, size: 22 * unit))
                            .foregroundStyle(Ink.dim)
                        Spacer()
                        Text("PLAYED IN AETHER")
                            .font(.custom(AETHERFont.sans, size: 18 * unit).weight(.medium))
                            .tracking(3 * unit)
                            .foregroundStyle(Ink.dim)
                    }
                }
                .padding(64 * unit)
            }
        }
        .background(Ink.black)
    }

    private static func length(_ ms: Int64?) -> String {
        guard let ms, ms > 0 else { return "--:--" }
        let seconds = Int(ms / 1000)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
