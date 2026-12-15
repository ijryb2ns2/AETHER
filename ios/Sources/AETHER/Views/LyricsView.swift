// LyricsView.swift — AETHER (iOS)
// Lyrics on the Now Playing sheet, from AETHERCore's lyrics chain (LRCLIB and the timed-lyric
// libraries) with line timing and honest empty states. Only looks up once Timed Lyrics is on
// in Settings. GPL-3.0 — AETHER.

import SwiftUI

struct LyricsView: View {
    @EnvironmentObject private var player: FakePlayer
    @StateObject private var lyrics = LyricsService()
    let track: Track

    private var activeLineIndex: Int? {
        let lines = lyrics.document?.syncedLines ?? []
        guard !lines.isEmpty else { return nil }
        return max(0, LyricsTiming.activeIndex(lines, player.state.positionMs))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Strapline(text: "Lyrics · \(lyrics.document?.provider ?? "Lyrics")")
                    Text(track.title).font(AETHERFont.display(28)).foregroundStyle(.white).lineLimit(2)
                    Text(track.artistLine).font(AETHERFont.meta(14)).foregroundStyle(Ink.grey).lineLimit(1)
                }
                Spacer()
                Button { Task { await lyrics.reload(track: track) } } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.white).padding(10)
                }
                .buttonStyle(.plain).accessibilityLabel("Retry lyrics lookup")
            }

            if lyrics.isLoading {
                ProgressView("Looking up lyrics…").tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let document = lyrics.document, !document.syncedLines.isEmpty {
                syncedLyrics(document)
            } else if let document = lyrics.document, !document.plainLines.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(document.plainLines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(AETHERFont.display(23)).foregroundStyle(.white.opacity(0.88))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if lyrics.document?.instrumental == true {
                ContentUnavailableView("Instrumental", systemImage: "waveform",
                                       description: Text("This recording has no sung lyrics."))
                    .foregroundStyle(Ink.grey).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    lyrics.errorMessage ?? "Lyrics unavailable",
                    systemImage: "text.quote",
                    description: Text("Lyrics are requested from AETHER's lyrics providers only when Timed Lyrics is enabled in Settings. AETHER sends the song title, artist, album and duration to find a match.")
                )
                .foregroundStyle(Ink.grey).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.black.ignoresSafeArea())
        .task(id: track.id.value) { await lyrics.load(track: track) }
    }

    @ViewBuilder
    private func syncedLyrics(_ document: LyricsDocument) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    ForEach(Array(document.syncedLines.enumerated()), id: \.offset) { index, line in
                        Text(line.text)
                            .font(AETHERFont.display(index == activeLineIndex ? 29 : 23))
                            .foregroundStyle(index == activeLineIndex ? .white : Ink.grey.opacity(0.65))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(.vertical, 60)
            }
            .onChange(of: activeLineIndex) { _, index in
                guard let index else { return }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.86)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
            .onAppear { if let activeLineIndex { proxy.scrollTo(activeLineIndex, anchor: .center) } }
        }
    }
}

/// Compact live-lyrics column for the wide iPad player. It shares the playback clock, not a separate timer.
struct LyricsPanelView: View {
    @StateObject private var lyrics = LyricsService()
    let track: Track
    let positionMs: Int64

    private var activeLine: Int? {
        let lines = lyrics.document?.syncedLines ?? []
        guard !lines.isEmpty else { return nil }
        return max(0, LyricsTiming.activeIndex(lines, positionMs))
    }

    var body: some View {
        Group {
            if lyrics.isLoading {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lines = lyrics.document?.syncedLines, !lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                Text(line.text)
                                    .font(AETHERFont.body(index == activeLine ? 15 : 13))
                                    .foregroundStyle(index == activeLine ? .white : Ink.grey.opacity(0.6))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                            }
                        }
                    }
                    .onChange(of: activeLine) { _, index in
                        if let index { withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { proxy.scrollTo(index, anchor: .center) } }
                    }
                }
            } else if let lines = lyrics.document?.plainLines, !lines.isEmpty {
                ScrollView { Text(lines.joined(separator: "\n\n")).font(AETHERFont.body(13)).foregroundStyle(Ink.grey) }
            } else if lyrics.document?.instrumental == true {
                Text("Instrumental.").font(AETHERFont.meta(11)).foregroundStyle(Ink.grey)
            } else {
                Text(lyrics.errorMessage ?? "Timed lyrics are off or unavailable.")
                    .font(AETHERFont.meta(11)).foregroundStyle(Ink.grey)
            }
        }
        .task(id: track.id.value) { await lyrics.load(track: track) }
    }
}
