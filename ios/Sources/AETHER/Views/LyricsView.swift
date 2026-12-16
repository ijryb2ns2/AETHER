// LyricsView.swift — AETHER (iOS)
// Lyrics on the Now Playing sheet, from AETHERCore's lyrics chain (LRCLIB and the timed-lyric
// libraries) with line timing and honest empty states. Only looks up once Timed Lyrics is on
// in Settings. GPL-3.0 — AETHER.

import SwiftUI

struct LyricsView: View {
    @EnvironmentObject private var player: FakePlayer
    @StateObject private var lyrics = LyricsService()
    @AppStorage("aether.settings.lyricsStyle") private var style = 0
    @AppStorage("aether.settings.romanise") private var romanise = false
    @AppStorage("aether.settings.latinFirst") private var latinFirst = false
    let track: Track

    /// The line as the listener reads it: romanised when they asked for that.
    private func shown(_ text: String) -> String {
        romanise ? Romaniser.latin(text) : text
    }

    /// The original script, when Latin script first is on and the reading differs.
    private func original(_ text: String) -> String? {
        guard romanise, latinFirst else { return nil }
        let latin = Romaniser.latin(text)
        return latin == text ? nil : text
    }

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
                            VStack(alignment: .leading, spacing: 3) {
                                Text(shown(line)).font(AETHERFont.display(23))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .fixedSize(horizontal: false, vertical: true)
                                if let original = original(line) {
                                    Text(original).font(AETHERFont.meta(12)).foregroundStyle(Ink.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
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

    /// Verse (a sheet that follows the song), Constellations (a few lines adrift round the one
    /// being sung), Line (one line at a time, karaoke's own shape) — Settings → Lyrics layout.
    @ViewBuilder
    private func syncedLyrics(_ document: LyricsDocument) -> some View {
        switch style {
        case 1: constellations(document)
        case 2: singleLine(document)
        default: verse(document)
        }
    }

    @ViewBuilder
    private func constellations(_ document: LyricsDocument) -> some View {
        let lines = document.syncedLines
        let active = min(max(activeLineIndex ?? 0, 0), max(0, lines.count - 1))
        GeometryReader { geo in
            ZStack {
                ForEach(Array(max(0, active - 2)...min(lines.count - 1, active + 2)), id: \.self) { index in
                    let distance = index - active
                    VStack(spacing: 4) {
                        Text(shown(lines[index].text))
                            .font(AETHERFont.display(index == active ? 30 : (abs(distance) == 1 ? 19 : 15)))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(index == active ? .white : Ink.grey.opacity(abs(distance) == 1 ? 0.6 : 0.28))
                            .fixedSize(horizontal: false, vertical: true)
                        if index == active, let original = original(lines[index].text) {
                            Text(original).font(AETHERFont.meta(11)).foregroundStyle(Ink.dim)
                        }
                    }
                    .frame(width: geo.size.width * 0.82)
                    .offset(x: CGFloat(distance) * geo.size.width * 0.05, y: CGFloat(distance) * 96)
                    .blur(radius: abs(distance) == 2 ? 1.5 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: active)
        }
    }

    @ViewBuilder
    private func singleLine(_ document: LyricsDocument) -> some View {
        let lines = document.syncedLines
        let active = min(max(activeLineIndex ?? 0, 0), max(0, lines.count - 1))
        VStack(spacing: 16) {
            Spacer()
            Text(shown(lines[active].text))
                .font(AETHERFont.display(34))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.snappy(duration: 0.2), value: active)
            if let original = original(lines[active].text) {
                Text(original).font(AETHERFont.meta(13)).foregroundStyle(Ink.dim)
            }
            if lines.indices.contains(active + 1) {
                Text(shown(lines[active + 1].text))
                    .font(AETHERFont.display(21))
                    .foregroundStyle(Ink.grey.opacity(0.45))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func verse(_ document: LyricsDocument) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    ForEach(Array(document.syncedLines.enumerated()), id: \.offset) { index, line in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(shown(line.text))
                                .font(AETHERFont.display(index == activeLineIndex ? 29 : 23))
                                .foregroundStyle(index == activeLineIndex ? .white : Ink.grey.opacity(0.65))
                                .fixedSize(horizontal: false, vertical: true)
                            if let original = original(line.text) {
                                Text(original).font(AETHERFont.meta(11)).foregroundStyle(Ink.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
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
    @AppStorage("aether.settings.romanise") private var romanise = false
    let track: Track
    let positionMs: Int64

    private func shown(_ text: String) -> String {
        romanise ? Romaniser.latin(text) : text
    }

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
                                Text(shown(line.text))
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
