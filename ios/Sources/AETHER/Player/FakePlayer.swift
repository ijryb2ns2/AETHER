// FakePlayer.swift — AETHER (iOS)
// The app's one player. Demo-library tracks advance their position on a timer with no sound
// ("fake data"); YouTube Music tracks resolve a real stream through AETHERCore's resolver and
// play it with AVPlayer, with lock-screen controls, the Now Playing info centre and the audio
// session handled here. GPL-3.0 — AETHER.

import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class FakePlayer: ObservableObject {
    @Published var state = PlaybackState()
    @Published var currentTrack: Track
    @Published private(set) var playbackError: String?
    @Published private(set) var isLoadingStream = false
    let tracks: [Track]

    /// What plays now, in order: the demo library while a demo track plays, otherwise the queue
    /// the listener opened (a playlist, an album, a search result).
    @Published private(set) var queue: [Track] = []

    private var timer: Timer?
    private var audioPlayer: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var artworkTask: Task<Void, Never>?
    private var artworkLoadedFor: String?
    private var streamTask: Task<Void, Never>?
    private var taskToken = 0
    private var activeStreamID: String?
    private let streamResolver = YouTubeMusicStreamResolver()
    private var remoteCommandsConfigured = false

    init(tracks: [Track] = FakeLibrary.tracks) {
        self.tracks = tracks
        self.currentTrack = tracks.first ?? Track(
            id: .of(source: "fake", key: "empty"), title: "Nothing", artists: [])
        self.queue = tracks
        state.durationMsForProgress = currentTrack.durationMs
        configureRemoteCommands()
        configureAudioSessionNotifications()
    }

    var isPlaying: Bool { state.status == .playing }
    var progress: Double { state.progress }

    /// The rows to show as Up Next: from the current track on.
    var upNextTracks: [Track] {
        guard queue.indices.contains(state.trackIndex) else { return [] }
        return Array(queue[state.trackIndex...])
    }

    /// The whole queue in order (now playing first), as Now Playing's Up Next lists it.
    var queueTracks: [Track] { upNextTracks }

    /// True when the current track is playing real audio (a resolved YouTube Music stream).
    var isStreaming: Bool { activeStreamID != nil }

    // MARK: Demo library

    func play(track: Track) {
        play(queue: tracks, startAt: tracks.firstIndex(where: { $0.id == track.id }) ?? 0, openStreams: false)
    }

    /// Resolve and play the selected YouTube Music item in AETHER, keeping `queue` as Up Next.
    func playYouTube(_ video: YouTubePlaylistVideo, queue: [YouTubePlaylistVideo] = []) async {
        let list = queue.isEmpty ? [video] : queue
        let queued = list.map { $0.playableTrack }
        let start = queued.firstIndex(where: { $0.id.key == video.id }) ?? 0
        play(queue: queued, startAt: start, openStreams: true)
    }

    /// Plays `track` within `queue` (the list that becomes Up Next from it).
    func play(track: Track, in list: [Track]) {
        let start = list.firstIndex(where: { $0.id == track.id }) ?? 0
        play(queue: list.isEmpty ? [track] : list, startAt: start,
             openStreams: track.id.source == YTSource.source)
    }

    func play(queue newQueue: [Track], startAt index: Int, openStreams: Bool = true) {
        guard !newQueue.isEmpty else { return }
        streamTask?.cancel()
        streamTask = nil
        clearAudioPlayer()
        queue = newQueue
        state.trackIndex = min(max(index, 0), newQueue.count - 1)
        currentTrack = newQueue[state.trackIndex]
        state.positionMs = 0
        state.durationMsForProgress = currentTrack.durationMs
        playbackError = nil
        if openStreams && currentTrack.id.source == YTSource.source {
            state.status = .loading
            startStream(for: currentTrack)
        } else {
            activeStreamID = nil
            state.status = .playing
            updateNowPlayingInfo()
            startTimer()
        }
        objectWillChange.send()
    }

    func playQueueTrack(_ track: Track) {
        guard let index = queue.firstIndex(where: { $0.id == track.id }) else { return }
        play(queue: queue, startAt: index, openStreams: true)
    }

    // MARK: Transport

    func toggle() {
        if let audioPlayer, activeStreamID != nil {
            if isPlaying {
                audioPlayer.pause()
                state.pause()
            } else {
                if state.status == .ended || state.positionMs >= (state.durationMsForProgress ?? Int64.max) {
                    audioPlayer.seek(to: .zero)
                    state.positionMs = 0
                }
                audioPlayer.play()
                state.status = .playing
            }
            updateNowPlayingInfo()
            objectWillChange.send()
            return
        }
        if state.status == .loading && activeStreamID != nil { return }
        state.toggle(tracks: queue)
        isPlaying ? startTimer() : stopTimer()
        updateNowPlayingInfo()
    }

    func next() {
        guard !queue.isEmpty else { return }
        advance(by: 1)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if state.positionMs > 3_000 {
            seek(toMs: 0)
            return
        }
        if state.shuffle && queue.count > 1 {
            let candidates = queue.indices.filter { $0 != state.trackIndex }
            if let pick = candidates.randomElement() {
                play(queue: queue, startAt: pick, openStreams: queue[pick].id.source == YTSource.source)
                return
            }
        }
        advance(by: -1)
    }

    private func advance(by delta: Int) {
        guard !queue.isEmpty else { return }
        if delta > 0, state.trackIndex == queue.count - 1, state.repeatMode == .off {
            if let audioPlayer { audioPlayer.pause() } else { stopTimer() }
            state.status = .ended
            updateNowPlayingInfo()
            objectWillChange.send()
            return
        }
        let count = queue.count
        let nextIndex: Int
        if state.shuffle && count > 1 && delta > 0 {
            let candidates = queue.indices.filter { $0 != state.trackIndex }
            nextIndex = candidates.randomElement() ?? ((state.trackIndex + 1) % count)
        } else {
            nextIndex = (state.trackIndex + delta + count) % count
        }
        play(queue: queue, startAt: nextIndex, openStreams: queue[nextIndex].id.source == YTSource.source)
    }

    func seek(fraction: Double) {
        let duration = state.durationMsForProgress ?? currentTrack.durationMs
        guard let duration, duration > 0 else { return }
        seek(toMs: Int64(Double(duration) * fraction))
    }

    func seek(toMs ms: Int64) {
        let position = max(0, ms)
        state.seek(toMs: position, durationMs: state.durationMsForProgress ?? currentTrack.durationMs)
        if let audioPlayer {
            audioPlayer.seek(to: CMTime(value: position, timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
        objectWillChange.send()
    }

    func toggleShuffle() {
        state.shuffle.toggle()
        objectWillChange.send()
    }

    func cycleRepeat() {
        state.repeatMode = state.repeatMode == .off ? .all : (state.repeatMode == .all ? .one : .off)
        objectWillChange.send()
    }

    // MARK: Real streams

    private func startStream(for track: Track) {
        let videoId = track.id.key
        activeStreamID = videoId
        taskToken += 1
        let token = taskToken
        isLoadingStream = true
        stopTimer()
        updateNowPlayingInfo()
        streamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.streamResolver.resolve(videoID: videoId)
                guard !Task.isCancelled, self.taskToken == token, self.activeStreamID == videoId else { return }
                try self.configureAudioSession()
                var options: [String: Any] = [:]
                var headers = stream.headers
                headers["User-Agent"] = stream.userAgent
                if !headers.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = headers }
                let asset = AVURLAsset(url: stream.url, options: options)
                let item = AVPlayerItem(asset: asset)
                let newPlayer = AVPlayer(playerItem: item)
                self.audioPlayer = newPlayer
                self.attachPlaybackObservers(to: newPlayer, item: item, videoId: videoId)
                self.isLoadingStream = false
                self.state.status = .playing
                self.state.positionMs = 0
                self.state.durationMsForProgress = track.durationMs
                newPlayer.play()
                self.updateNowPlayingInfo()
                self.objectWillChange.send()
            } catch is CancellationError {
                return
            } catch {
                guard self.taskToken == token, self.activeStreamID == videoId else { return }
                self.isLoadingStream = false
                self.state.status = .error
                self.playbackError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.updateNowPlayingInfo()
                self.objectWillChange.send()
            }
        }
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
        try session.setActive(true)
    }

    private func attachPlaybackObservers(to player: AVPlayer, item: AVPlayerItem, videoId: String) {
        let token = taskToken
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.taskToken == token, self.activeStreamID == videoId, item.status == .failed else { return }
                self.playbackError = item.error?.localizedDescription ?? "The audio stream could not be decoded."
                self.state.status = .error
                // What was served for this song is refused: the next walk skips it.
                Task { [resolver = self.streamResolver] in await resolver.forget(videoID: videoId) }
                self.updateNowPlayingInfo()
                self.objectWillChange.send()
            }
        }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self, self.taskToken == token, self.activeStreamID == videoId else { return }
                switch player.timeControlStatus {
                case .playing: self.state.status = .playing
                case .waitingToPlayAtSpecifiedRate: self.state.status = .buffering
                case .paused:
                    if self.state.status != .ended && self.state.status != .error { self.state.status = .paused }
                @unknown default: break
                }
                self.updateNowPlayingInfo()
                self.objectWillChange.send()
            }
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.taskToken == token, self.activeStreamID == videoId else { return }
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
                if self.state.repeatMode == .one {
                    self.seek(toMs: 0)
                    self.audioPlayer?.play()
                } else {
                    self.advance(by: 1)
                }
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
                       self.activeStreamID != nil {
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
        if let duration = state.durationMsForProgress ?? currentTrack.durationMs {
            info[MPMediaItemPropertyPlaybackDuration] = Double(duration) / 1000
        }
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
        activeStreamID = nil
        isLoadingStream = false
        audioPlayer?.pause()
        audioPlayer = nil
    }

    // MARK: Demo timer (no sound)

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ended = self.state.tick(dtMs: 250, durationMs: self.currentTrack.durationMs)
                if ended {
                    if self.state.repeatMode == .one {
                        self.state.positionMs = 0
                        self.state.status = .playing
                    } else {
                        self.advance(by: 1)
                    }
                }
                self.objectWillChange.send()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
        if let timeObserver, let audioPlayer { audioPlayer.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }
}
