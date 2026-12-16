// NowPlayingView.swift — AETHER (iOS)
// Full-screen Now Playing. Layout is decided by AVAILABLE SIZE only
// (AETHERCore.NowPlayingLayout), never by device model or a hard
// portrait/landscape flag — Phase 2b acceptance requirement.
//
//   Narrow (stacked):  cover on top, title, dial, controls below.
//                      Compact widths (iPhone, width < 500) use the compact
//                      tuning in NowPlayingLayout.stackedMetrics so the whole
//                      instrument fits one phone screen; iPad portrait keeps
//                      the roomier print.
//   Wide (columns):    cover | title+dial+controls | queue/lyrics.
//
// Split-view, multitasking, iPhone and iPad sizes all flow through GeometryReader.
// GPL-3.0 — AETHER (GHOSTxASR/AETHER).

import AVFoundation
import SwiftUI
import UIKit

struct NowPlayingView: View {
    @EnvironmentObject var player: FakePlayer
    @EnvironmentObject private var favorites: FavoriteTracks
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @ObservedObject private var device = DeviceLibrary.shared
    @State private var queueCollapsed = false
    @State private var showLyrics = false
    @State private var showCastInfo = false
    @State private var showCard = false
    @State private var showVideoInfo = false
    var onClose: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width), h = Double(geo.size.height)
            let mode = NowPlayingLayout.mode(width: w, height: h)
            ZStack {
                Ink.black
                ambient
                if mode == .columns {
                    columns(width: w, height: h)
                } else {
                    stacked(width: w, height: h)
                }
            }
            .background(Ink.black)
        }
        .background(Ink.black.ignoresSafeArea())
        .statusBarHidden(true)
        .sheet(isPresented: $showLyrics) {
            LyricsView(track: player.currentTrack)
                .environmentObject(player)
                .environmentObject(favorites)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.black)
        }
        .sheet(isPresented: $showCard) {
            SongCardSheet(track: player.currentTrack)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.black)
        }
        .alert("Casting isn’t available yet", isPresented: $showCastInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("AETHER can open playlists in YouTube Music, but does not control Cast devices in this version.")
        }
        .alert("No video for this song", isPresented: $showVideoInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.playbackError ?? "The service didn’t offer pictures for this recording. The sound plays on.")
        }
    }

    /// This song's own radio, from the song playing now.
    private func startRadio() {
        let video = YouTubePlaylistVideo(track: player.currentTrack)
        Task {
            let queue = await youtube.radio(for: video)
            guard let first = queue.first else { return }
            await player.playYouTube(first, queue: queue)
        }
    }

    /// How long the sleep timer has left, as a clock reads it.
    private func sleepText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        if total >= 3600 { return "\(total / 3600) h \(String(format: "%02d", (total % 3600) / 60)) m" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var statusLine: String {
        if let remaining = player.sleepTimer.remaining { return "Sleep in \(sleepText(remaining))" }
        if player.sleepTimer.atEndOfTrack { return "Sleep after this song" }
        return player.currentTrack.id.source == YTSource.source
            ? "YOUTUBE MUSIC · PLAYING IN AETHER" : "DEMO PREVIEW · NO AUDIO"
    }

    /// The one progress the dial, the time row and the lyrics all read: the player's.
    private var positionMs: Int64 { player.state.positionMs }

    // MARK: - Narrow: cover top, controls bottom

    private func stacked(width: Double, height: Double) -> some View {
        let cover = NowPlayingLayout.stackedCoverSize(width: width, height: height)
        let metrics = NowPlayingLayout.stackedMetrics(width: width)
        return ScrollView {
            VStack(spacing: CGFloat(metrics.spacing)) {
                header()
                coverView(width: CGFloat(cover))
                titleBlock(titleSize: CGFloat(metrics.titleSize))
                ClockDial(progress: player.progress) { player.seek(fraction: $0) }
                    .frame(height: CGFloat(metrics.dialHeight))
                    .padding(.horizontal, 24)
                timeRow
                controls(compact: metrics.compact)
                    .padding(.vertical, metrics.compact ? 4 : 12)
                Strapline(text: statusLine)
                    .padding(.top, metrics.compact ? 0 : 8)
            }
            .padding(.horizontal, Ink.edgePadding)
            .padding(.vertical, CGFloat(metrics.verticalPadding))
        }
    }

    // MARK: - Wide: cover | controls | queue/lyrics

    private func columns(width: Double, height: Double) -> some View {
        let sidebarAvailable = NowPlayingLayout.showsSideColumn(width: width, height: height)
        let showSideColumn = sidebarAvailable && !queueCollapsed
        let columnWidth = NowPlayingLayout.columnsMainColumnWidth(
            width: width, sideColumn: showSideColumn
        )
        let artworkWidth = NowPlayingLayout.columnsArtworkWidth(
            width: width, sideColumn: showSideColumn
        )
        let artworkHeight = NowPlayingLayout.columnsArtworkHeight(
            width: width, height: height, sideColumn: showSideColumn
        )
        // Drop the dial toward the transport row on tall layouts, while keeping
        // a small-window guard so the dial and controls never overlap.
        let clockDrop = min(56, max(0, (artworkHeight - 380) * 0.15))
        return HStack(alignment: .top, spacing: CGFloat(NowPlayingLayout.columnsGap)) {
            // Portrait album art and the transparent control canvas use equal main-column widths.
            // The column scrolls rather than clips: a long album name or a message must never have
            // its last line pushed off the bottom of the window.
            ScrollView(.vertical) {
                VStack(spacing: 16) {
                    header(showQueueToggle: sidebarAvailable)
                    coverView(width: CGFloat(artworkWidth), height: CGFloat(artworkHeight))
                    titleBlock()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: CGFloat(columnWidth))
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: CGFloat(columnWidth), alignment: .top)

            VStack(spacing: 0) {
                ClockDial(progress: player.progress) { player.seek(fraction: $0) }
                    .frame(height: CGFloat(min(artworkWidth * 0.62, 360)))
                    .frame(maxWidth: .infinity)
                    .padding(.top, CGFloat(clockDrop))
                timeRow
                    .padding(.top, 12)
                Strapline(text: statusLine)
                    .padding(.top, 12)
                Spacer(minLength: 24)
                controls(compact: columnWidth < 440)
                    .padding(.bottom, 12)
            }
            // No separate glass card: the dial and transport controls float on
            // the same black canvas instead of a mismatched grey rectangle.
            .frame(width: CGFloat(columnWidth), height: CGFloat(artworkHeight))
            // Align the control column with the portrait artwork below its header.
            .padding(.top, 60)

            if showSideColumn {
                sideColumn.frame(width: CGFloat(NowPlayingLayout.sideColumnWidth))
            }
        }
        .padding(.horizontal, Ink.edgePadding)
        .padding(.vertical, 16)
    }

    // MARK: - Shared parts

    private func header(showQueueToggle: Bool = false) -> some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .foregroundStyle(.white)
                    .padding(10)
                    .glass(cornerRadius: 20)
            }
            Spacer()
            Strapline(text: "Now Playing")
            Spacer()
            HStack(spacing: 8) {
                if showQueueToggle {
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                            queueCollapsed.toggle()
                        }
                    } label: {
                        Image(systemName: queueCollapsed ? "sidebar.right" : "sidebar.left")
                            .foregroundStyle(.white)
                            .padding(10)
                            .glass(cornerRadius: 20)
                    }
                    .accessibilityLabel(queueCollapsed ? "Show Up Next" : "Hide Up Next")
                }
                Menu {
                    Section("Sleep timer") {
                        if player.sleepTimer.isOn {
                            Button("Turn it off", role: .destructive) { player.cancelSleepTimer() }
                        }
                        ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                            Button("\(minutes) minutes") { player.startSleepTimer(minutes: minutes) }
                        }
                        Button("After this song") { player.sleepAtEndOfTrack() }
                    }
                    Section {
                        Button { showLyrics = true } label: {
                            Label("Lyrics", systemImage: "text.quote")
                        }
                        Button { toggleVideo() } label: {
                            Label(player.showsVideo ? "Show the cover" : "Show the video",
                                  systemImage: player.showsVideo ? "photo" : "play.rectangle")
                        }
                        Button { favorites.toggle(player.currentTrack) } label: {
                            Label(favorites.contains(player.currentTrack) ? "Remove from Keep" : "Keep this song",
                                  systemImage: favorites.contains(player.currentTrack) ? "heart.slash" : "heart")
                        }
                        Button { showCard = true } label: {
                            Label("Share a card", systemImage: "square.and.arrow.up")
                        }
                        Button { startRadio() } label: {
                            Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                        }
                        Button { Task { await device.keep(player.currentTrack) } } label: {
                            Label(device.fileURL(for: player.currentTrack.id.value) == nil
                                  ? "Keep offline" : "Kept on this phone", systemImage: "arrow.down.circle")
                        }
                    }
                } label: {
                    Image(systemName: player.sleepTimer.isOn ? "moon.zzz.fill" : "ellipsis")
                        .foregroundStyle(player.sleepTimer.isOn ? Ink.signal : .white)
                        .padding(10)
                        .glass(cornerRadius: 20)
                }
                .accessibilityLabel("Player options")
            }
        }
    }

    /// A cover that can be fetched: the service's own URL, or a file the listener imported.
    static func isArtwork(_ url: URL) -> Bool {
        url.scheme == "https" || url.scheme == "file"
    }

    private func coverView(width: CGFloat, height: CGFloat? = nil) -> some View {
        let artwork = player.currentTrack.artwork.url(px: 800) ?? "statue-hera"
        return Group {
            if player.showsVideo {
                VideoSurface(player: player.surfacePlayer)
            } else if let url = URL(string: artwork), Self.isArtwork(url) {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Ink.coal }
            } else if let image = UIImage(named: artwork) {
                Image(uiImage: image).resizable().scaledToFill()
            } else { Ink.coal }
        }
        .frame(width: width, height: height ?? width)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
    }

    private func titleBlock(titleSize: CGFloat = 28) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(player.currentTrack.title)
                .font(AETHERFont.display(titleSize))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(player.currentTrack.artistLine)
                .font(AETHERFont.body(16))
                .foregroundStyle(Ink.grey)
                .lineLimit(1)
            if let album = player.currentTrack.album?.title {
                Text(album.uppercased())
                    .font(AETHERFont.label(10))
                    .tracking(1.2)
                    .foregroundStyle(Ink.dim)
            }
            if player.state.status == .loading {
                HStack(spacing: 8) {
                    ProgressView().tint(Ink.grey).scaleEffect(0.8)
                    Text("Resolving audio stream…").font(AETHERFont.meta(11)).foregroundStyle(Ink.grey)
                }
            }
            if let error = player.playbackError {
                Text(error).font(AETHERFont.meta(11)).foregroundStyle(Ink.signal).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timeRow: some View {
        HStack {
            Text(timeString(positionMs))
                .font(AETHERFont.micro(9))
                .foregroundStyle(Ink.grey)
            Spacer()
            Text(timeString(player.state.durationMsForProgress ?? player.currentTrack.durationMs))
                .font(AETHERFont.micro(9))
                .foregroundStyle(Ink.grey)
        }
        .padding(.horizontal, 4)
    }

    private func controls(compact: Bool = false) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: compact ? 20 : 36) {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(player.state.shuffle ? Ink.signal : Ink.grey)
                }
                .buttonStyle(.plain)
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(.title2).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.title2).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.state.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundStyle(player.state.repeatMode == .off ? Ink.grey : Ink.signal)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: compact ? 10 : 24) {
                Button { showLyrics = true } label: {
                    Label("Lyrics", systemImage: "text.quote")
                }
                Button { toggleVideo() } label: {
                    Label(player.showsVideo ? "Cover" : "Video",
                          systemImage: player.showsVideo ? "photo" : "play.rectangle")
                }
                .opacity(player.canShowVideo ? 1 : 0.5)
                VStack(spacing: 4) {
                    AirPlayRoutePicker()
                        .frame(width: 26, height: 22)
                    Text("Output")
                        .font(AETHERFont.label(compact ? 8 : 9))
                        .foregroundStyle(Ink.grey)
                }
                .accessibilityLabel("Choose where the sound goes")
                Button { showCastInfo = true } label: {
                    Label("Cast", systemImage: "tv")
                }
                Button { favorites.toggle(player.currentTrack) } label: {
                    Label(favorites.contains(player.currentTrack) ? "Saved" : "Keep",
                          systemImage: favorites.contains(player.currentTrack) ? "heart.fill" : "heart")
                }
            }
            .buttonStyle(.plain)
            .font(AETHERFont.label(compact ? 8 : 9))
            .foregroundStyle(Ink.grey)
            .labelStyle(.titleAndIcon)
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Strapline(text: "Up next")
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(queuedTracks) { track in
                        Button { player.playQueueTrack(track) } label: {
                            HStack(spacing: 10) {
                                let artwork = track.artwork.url(px: 100) ?? "statue-hera"
                                Group {
                                    if let url = URL(string: artwork), Self.isArtwork(url) {
                                        AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Ink.coal }
                                    } else if let image = UIImage(named: artwork) {
                                        Image(uiImage: image).resizable().scaledToFill()
                                    } else { Ink.coal }
                                }
                                .frame(width: 36, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(track.title).font(AETHERFont.body(13)).foregroundStyle(.white).lineLimit(1)
                                    Text(track.artistLine).font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(6)
                            .background(track.id == player.currentTrack.id ? Ink.coal : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { player.playQueueTrack(track) } label: {
                                Label("Play now", systemImage: "play.fill")
                            }
                            Button { player.playNext(track) } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            if track.id != player.currentTrack.id {
                                Button(role: .destructive) { player.removeFromQueue(track) } label: {
                                    Label("Remove from queue", systemImage: "minus.circle")
                                }
                            }
                        }
                    }
                }
            }
            Divider().background(Ink.hairline)
            Strapline(text: "Lyrics")
            LyricsPanelView(track: player.currentTrack, positionMs: positionMs)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(16)
        .glass(cornerRadius: 20)
    }

    private var queuedTracks: [Track] { player.queueTracks }

    private var ambient: some View {
        // Four soft blobs from the cover's palette idea — static fake colours.
        ZStack {
            Circle().fill(Ink.coal).frame(width: 420, height: 420).offset(x: -140, y: -220).opacity(0.9)
            Circle().fill(Color(red: 0.12, green: 0.12, blue: 0.16)).frame(width: 380, height: 380).offset(x: 160, y: -180)
            Circle().fill(Color(red: 0.10, green: 0.10, blue: 0.12)).frame(width: 360, height: 360).offset(x: 140, y: 240)
        }
        .blur(radius: 60)
        .opacity(0.8)
    }

    private func timeString(_ ms: Int64?) -> String {
        guard let ms else { return "--:--" }
        let s = Int(ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Video

    /// The pictures of the song being played, drawn by the player that plays its sound.
    private func toggleVideo() {
        guard player.canShowVideo else {
            showVideoInfo = true
            return
        }
        player.toggleVideo()
    }
}

/// An `AVPlayerLayer` in SwiftUI: the service's pictures are silent and joined to the audio, so the
/// layer draws from the same player the transport already drives.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.attach(player)
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) { view.attach(player) }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    func attach(_ player: AVPlayer?) {
        if playerLayer.player !== player { playerLayer.player = player }
        playerLayer.videoGravity = .resizeAspect
    }
}
