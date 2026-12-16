// PlaybackPreferencesView.swift — persistent iOS counterparts for AETHER's playback settings.
// GPL-3.0 — AETHER.

import SwiftUI

struct PlaybackPreferencesView: View {
    @AppStorage("aether.settings.dataSaver") private var dataSaver = false
    @AppStorage("aether.settings.automix") private var automix = false
    @AppStorage("aether.settings.haptics") private var haptics = true
    @AppStorage("aether.settings.reduceMotion") private var reduceMotion = false
    @AppStorage("aether.settings.fullScreen") private var fullScreen = false
    @AppStorage("aether.settings.timedLyrics") private var timedLyrics = false
    @AppStorage("aether.settings.romanise") private var romanise = false
    @AppStorage("aether.settings.latinFirst") private var latinFirst = false
    @AppStorage("aether.settings.coverWords") private var coverWords = false
    @AppStorage("aether.settings.coverLight") private var coverLight = true
    @AppStorage("aether.settings.songVideo") private var songVideo = false
    @AppStorage("aether.settings.artistArt") private var artistArt = false
    @AppStorage("aether.settings.crossfade") private var crossfade = 0
    @AppStorage("aether.settings.replayGain") private var replayGain = 0
    @AppStorage("aether.settings.lyricsStyle") private var lyricsStyle = 0
    @AppStorage("aether.settings.coverTreatment") private var coverTreatment = 0
    @AppStorage("aether.settings.glass") private var simpleGlass = true

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            settingSection("I", "Sound") {
                PreferenceToggle(title: "Data saver", detail: "Prefer lower-bitrate streams on metered connections.", value: $dataSaver)
                PreferenceToggle(title: "Automix", detail: "Not on iOS: tempo- and beat-aware transitions need the on-device beat analysis AETHER runs on Android.", value: .constant(false), available: false)
                PreferenceChoice(title: "Crossfade", detail: "Blend the end of one song into the next. Songs played through the equaliser do not blend.", options: ["Off", "2s", "4s", "6s", "8s", "10s", "12s"], selection: $crossfade)
                PreferenceChoice(title: "ReplayGain", detail: "Not on iOS yet: AETHER does not read loudness tags here, so it cannot even the levels.", options: ["Off", "By song", "By album"], selection: $replayGain, available: false)
            }

            settingSection("II", "Feel") {
                PreferenceToggle(title: "Haptics", detail: "Use subtle tactile feedback for key actions.", value: $haptics)
                PreferenceToggle(title: "Reduce motion", detail: "Prefer simpler transitions and less animated movement.", value: $reduceMotion)
                PreferenceToggle(title: "Full screen player", detail: "Hide system bars while the player is open.", value: $fullScreen)
                PreferenceChoice(title: "Glass appearance", detail: "Choose the lighter-weight or richer glass treatment.", options: ["Simple", "Liquid"], selection: Binding(get: { simpleGlass ? 0 : 1 }, set: { simpleGlass = ($0 == 0) }))
            }

            settingSection("III", "Now Playing & Lyrics") {
                PreferenceToggle(title: "Timed lyrics", detail: "Allow LRCLIB lookups using the current track details.", value: $timedLyrics)
                if timedLyrics {
                    Text("Lyrics providers can disclose the searched track title, artist, album, and duration to retrieve matching lyrics.")
                        .font(AETHERFont.meta(11)).foregroundStyle(Ink.dim)
                }
                PreferenceChoice(title: "Lyrics layout", detail: "Choose how lyrics are arranged on screen.", options: ["Verse", "Constellations", "Line"], selection: $lyricsStyle)
                PreferenceToggle(title: "Romanise lyrics", detail: "Show a Latin-script reading when available.", value: $romanise)
                if romanise {
                    PreferenceToggle(title: "Latin script first", detail: "Prioritise the romanised line in the lyrics layout.", value: $latinFirst)
                }
                PreferenceToggle(title: "Words on the cover", detail: "Show lyric text and queue context over the cover.", value: $coverWords)
                PreferenceToggle(title: "Light from the cover", detail: "Use the artwork palette as a soft player background.", value: $coverLight)
                PreferenceToggle(title: "Song video", detail: "Allow supported music-video or animated-art treatments.", value: $songVideo)
                PreferenceChoice(title: "Cover treatment", detail: "Select a visual treatment for artwork.", options: ["Original", "Mono", "Halftone", "ASCII", "Dither"], selection: $coverTreatment)
            }

            settingSection("IV", "Artists & Albums") {
                PreferenceToggle(title: "Artist and album artwork", detail: "Allow supplementary artwork and artist information where supported.", value: $artistArt)
            }

            settingSection("V", "Privacy") {
                Text("AETHER has no analytics. These preferences are stored on this device. Network features only make requests when used or enabled; YouTube Music access uses your saved sign-in session.")
                    .font(AETHERFont.meta(13)).foregroundStyle(Ink.grey).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func settingSection<Content: View>(_ number: String, _ title: String,
                                                @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(number).font(AETHERFont.meta(13)).foregroundStyle(Ink.dim)
                Text(title.uppercased()).font(AETHERFont.label(12)).tracking(1.4).foregroundStyle(Ink.grey)
            }
            Rectangle().fill(Ink.hairline).frame(height: 1)
            content()
        }
    }
}

private struct PreferenceToggle: View {
    let title: String
    let detail: String
    @Binding var value: Bool
    /// A switch AETHER for iOS cannot honour is shown, explained, and not offered as a lie.
    var available = true

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AETHERFont.body(15)).foregroundStyle(.white)
                Text(detail).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $value).labelsHidden().tint(Ink.signal)
                .accessibilityLabel(title)
                .disabled(!available)
        }
        .padding(.vertical, 5)
        .opacity(available ? 1 : 0.45)
    }
}

private struct PreferenceChoice: View {
    let title: String
    let detail: String
    let options: [String]
    @Binding var selection: Int
    var available = true

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(AETHERFont.body(15)).foregroundStyle(.white)
            Text(detail).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).fixedSize(horizontal: false, vertical: true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(options.indices, id: \.self) { index in
                        Button { selection = index } label: {
                            Text(options[index])
                                .font(AETHERFont.meta(11))
                                .foregroundStyle(selection == index ? Ink.black : .white)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(selection == index ? Ink.signal : Ink.coal, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == index ? .isSelected : [])
                        .disabled(!available)
                    }
                }
            }
        }
        .padding(.vertical, 5)
        .opacity(available ? 1 : 0.45)
        .onChange(of: selection) { _, newValue in
            selection = min(max(newValue, 0), options.count - 1)
        }
    }
}
