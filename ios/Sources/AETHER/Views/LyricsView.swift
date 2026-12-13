// LyricsView.swift — honest empty-state panel until a licensed lyrics source exists.
// GPL-3.0 — AETHER.

import SwiftUI

struct LyricsView: View {
    let track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Strapline(text: "Lyrics")
                    Text(track.title)
                        .font(AETHERFont.display(28))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(track.artistLine)
                        .font(AETHERFont.meta(14))
                        .foregroundStyle(Ink.grey)
                        .lineLimit(1)
                }
                Spacer()
            }
            ContentUnavailableView(
                "Lyrics unavailable",
                systemImage: "text.quote",
                description: Text("Lyrics aren’t included with this demo track. The connected YouTube metadata service does not provide lyric text.")
            )
            .foregroundStyle(Ink.grey)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.black.ignoresSafeArea())
    }
}
