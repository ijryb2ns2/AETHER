// FakePlayer.swift — AETHER (iOS)
// AVPlayer-backed YouTube Music playback plus the bundled preview catalogue.
// GPL-3.0 — AETHER.

import AVFoundation
import Combine
import MediaPlayer
import Foundation
import UIKit

@MainActor
final class FakePlayer: ObservableObject {
    @Published var state = PlaybackState()
    @Published var currentTrack: Track
    @Published private(set) var playbackError: String?
    let tracks: [Track]
    private var timer: Timer?
    private var audioPlayer: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var artworkTask: Task<Void, Never>?
    private var artworkLoadedFor: String?
    private var youtubeQueue: [YouTubePlaylistVideo] = []
    private var youtubeIndex = 0
    private var activeYouTubeID: String?
    private let streamResolver = YouTubeMusicStreamResolver()
    private var remoteCommandsConfigured = false

    init(tracks: [Track] = FakeLibrary.tracks) {
        self.tracks = tracks
        self.currentTrack = tracks.first ?? Track(
            id: .of(source: "fake", key: "empty"), title: "Nothing", artists: [])
        state.durationMsForProgress = currentTrack.durationMs
        configureRemoteCommands()
        configureAudioSessionNotifications()
    }

    var isPlaying: Bool { state.status == .playing }
    var progress: Double { state.progress }
    var queueTracks: [Track] {
        guard !youtubeQueue.isEmpty else {
            return tracks.indices.contains(state.trackIndex) ? Array(tracks[state.trackIndex...]) : tracks
        }
        return youtubeQueue.map { video in
            Track(id: .of(source: "youtube", key: video.id), title: video.title,
                  artists: video.channelTitle.isEmpty ? [] : [ArtistRef(name: video.channelTitle)],
                  artwork: video.artworkURL.map { Artwork.single(url: $0.absoluteString, width: 800, height: 800) } ?? .none)
        }
    }

    func playQueueTrack(_ track: Track) {
        guard activeYouTubeID != nil else { play(track: track); return }
        guard let index = youtubeQueue.firstIndex(where: { $0.id == track.id.key }) else { return }
        youtubeIndex = index
        Task { await loadYouTubeAtCurrentIndex(startPlaying: true) }
    }

    func play(track: Track) {
        clearAudioPlayer()
        activeYouTubeID = nil
        youtubeQueue = []
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) { state.trackIndex = idx }
        currentTrack = track
        state.durationMsForProgress = track.durationMs
        state.positionMs = 0
        state.play(tracks: tracks)
        playbackError = nil
        updateNowPlayingInfo()
        startTimer()
    }

    /// Resolve and play the selected YouTube Music item in AETHER, keeping the result list as Up Next.
    func playYouTube(_ video: YouTubePlaylistVideo, queue: [YouTubePlaylistVideo] = []) async {
        let list = queue.isEmpty ? [video] : queue
        youtubeQueue = list
        youtubeIndex = list.firstIndex(where: { $0.id == video.id }) ?? 0
        await loadYouTubeAtCurrentIndex(startPlaying: true)
    }

    private func loadYouTubeAtCurrentIndex(startPlaying: Bool) async {
        guard youtubeQueue.indices.contains(youtubeIndex) else { return }
        let item = youtubeQueue[youtubeIndex]
        let artist = item.channelTitle
        let artwork = item.artworkURL.map { Artwork.single(url: $0.absoluteString, width: 800, height: 800) } ?? .none
        currentTrack = Track(id: .of(source: "youtube", key: item.id), title: item.title,
                             artists: artist.isEmpty ? [] : [ArtistRef(name: artist)], artwork: artwork)
        state.trackIndex = youtubeIndex
        state.positionMs = 0
        state.durationMsForProgress = nil
        state.status = .loading
        activeYouTubeID = item.id
        playbackError = nil
        stopTimer()
        clearAudioPlayer()
        updateNowPlayingInfo()
        do {
            try configureAudioSession()
            let stream = try await streamResolver.resolve(videoID: item.id)
            guard activeYouTubeID == item.id else { return }
            let asset = AVURLAsset(url: stream.url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": stream.userAgent]
            ])
            let playerItem = AVPlayerItem(asset: asset)
            let newPlayer = AVPlayer(playerItem: playerItem)
            audioPlayer = newPlayer
            attachPlaybackObservers(to: newPlayer, item: playerItem)
            state.status = startPlaying ? .playing : .paused
            if startPlaying { newPlayer.play() }
            updateNowPlayingInfo()
        } catch {
            guard activeYouTubeID == item.id else { return }
            state.status = .error
            playbackError = error.localizedDescription
            updateNowPlayingInfo()
        }
        objectWillChange.send()
    }

    func toggle() {
        if activeYouTubeID != nil, let audioPlayer {
            if isPlaying { audioPlayer.pause(); state.pause() }
            else {
                if state.status == .ended { audioPlayer.seek(to: .zero) }
                audioPlayer.play()
                state.status = .playing
            }
            updateNowPlayingInfo()
            objectWillChange.send()
            return
        }
        state.toggle(tracks: tracks)
        isPlaying ? startTimer() : stopTimer()
    }

    func next() {
        if activeYouTubeID != nil, !youtubeQueue.isEmpty {
            if youtubeIndex == youtubeQueue.count - 1 && state.repeatMode == .off {
                audioPlayer?.pause()
                state.status = .ended
                updateNowPlayingInfo()
                objectWillChange.send()
                return
            }
            youtubeIndex = (youtubeIndex + 1) % youtubeQueue.count
            Task { await loadYouTubeAtCurrentIndex(startPlaying: true) }
            return
        }
        clearAudioPlayer()
        if state.shuffle && tracks.count > 1 {
            let candidates = tracks.indices.filter { $0 != state.trackIndex }
            state.trackIndex = candidates.randomElement() ?? state.trackIndex
            state.positionMs = 0
            state.status = .playing
        } else {
            state.next(tracks: tracks)
        }
        currentTrack = tracks[state.trackIndex]
        state.durationMsForProgress = currentTrack.durationMs
        startTimer()
    }

    func previous() {
        if activeYouTubeID != nil, !youtubeQueue.isEmpty {
            if state.positionMs > 3_000 { seek(toMs: 0); return }
            youtubeIndex = (youtubeIndex - 1 + youtubeQueue.count) % youtubeQueue.count
            Task { await loadYouTubeAtCurrentIndex(startPlaying: true) }
            return
        }
        state.previous(tracks: tracks)
        currentTrack = tracks[state.trackIndex]
        state.durationMsForProgress = currentTrack.durationMs
        startTimer()
    }

    func seek(fraction: Double) {
        guard let duration = currentTrack.durationMs else {
            if let duration = audioPlayer?.currentItem?.duration, duration.isNumeric {
                seek(toMs: Int64(CMTimeGetSeconds(duration) * 1000 * fraction))
            }
            return
        }
        seek(toMs: Int64(Double(duration) * fraction))
    }

    private func seek(toMs: Int64) {
        let position = max(0, toMs)
        state.seek(toMs: position, durationMs: currentTrack.durationMs)
        if let audioPlayer {
            audioPlayer.seek(to: CMTime(value: position, timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
        objectWillChange.send()
    }

    func toggleShuffle() { state.shuffle.toggle() }
    func cycleRepeat() {
        state.repeatMode = state.repeatMode == .off ? .all : (state.repeatMode == .all ? .one : .off)
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
        try session.setActive(true)
    }

    private func attachPlaybackObservers(to player: AVPlayer, item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if item.status == .failed {
                    self.playbackError = item.error?.localizedDescription ?? "The audio stream could not be decoded."
                    self.state.status = .error
                    self.updateNowPlayingInfo()
                }
            }
        }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeYouTubeID != nil else { return }
                switch player.timeControlStatus {
                case .playing: self.state.status = .playing
                case .waitingToPlayAtSpecifiedRate: self.state.status = .buffering
                case .paused:
                    if self.state.status != .ended && self.state.status != .error { self.state.status = .paused }
                @unknown default: break
                }
                self.objectWillChange.send()
            }
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ms = CMTimeGetSeconds(time) * 1000
                if ms.isFinite { self.state.positionMs = Int64(max(0, ms)) }
                let duration = CMTimeGetSeconds(item.duration)
                if duration.isFinite && duration > 0 { self.state.durationMsForProgress = Int64(duration * 1000) }
                self.objectWillChange.send()
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.state.repeatMode == .one { self.seek(toMs: 0); self.audioPlayer?.play() }
                else { self.next() }
            }
        }
    }

    private func configureAudioSessionNotifications() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self,
                      let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                switch type {
                case .began:
                    self.audioPlayer?.pause()
                    if self.isPlaying { self.state.pause() }
                case .ended:
                    let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    if AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume),
                       self.activeYouTubeID != nil {
                        self.audioPlayer?.play()
                        self.state.status = .playing
                    }
                @unknown default: break
                }
                self.updateNowPlayingInfo()
                self.objectWillChange.send()
            }
        }
    }

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }; return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(toMs: Int64(event.positionTime * 1000)) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTrack.title,
            MPMediaItemPropertyArtist: currentTrack.artistLine,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(state.positionMs) / 1000
        ]
        if let duration = state.durationMsForProgress { info[MPMediaItemPropertyPlaybackDuration] = Double(duration) / 1000 }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadNowPlayingArtworkIfNeeded()
    }

    private func loadNowPlayingArtworkIfNeeded() {
        guard artworkLoadedFor != currentTrack.id.value,
              let raw = currentTrack.artwork.url(px: 400),
              let url = URL(string: raw), url.scheme == "https" else { return }
        artworkLoadedFor = currentTrack.id.value
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data), !Task.isCancelled else { return }
            guard let self, self.currentTrack.id.value == self.artworkLoadedFor else { return }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    private func clearAudioPlayer() {
        stopTimer()
        if let timeObserver, let audioPlayer { audioPlayer.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        itemStatusObservation = nil
        timeControlObservation = nil
        artworkTask?.cancel()
        artworkTask = nil
        artworkLoadedFor = nil
        audioPlayer?.pause()
        audioPlayer = nil
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ended = self.state.tick(dtMs: 250, durationMs: self.currentTrack.durationMs)
                if ended {
                    if self.state.repeatMode == .one { self.state.status = .playing }
                    else { self.next() }
                }
                self.objectWillChange.send()
            }
        }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }
    deinit {
        timer?.invalidate()
        if let timeObserver, let audioPlayer { audioPlayer.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }
}
