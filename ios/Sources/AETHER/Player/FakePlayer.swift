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
    /// Songs whose stream was refused once already: the second refusal is the answer.
    private var retriedStreamIDs: Set<String> = []
    /// Refusals in a row, so an album the service won't serve at all doesn't flicker through itself.
    private var consecutiveFailures = 0
    private let streamResolver = YouTubeMusicStreamResolver()
    private var remoteCommandsConfigured = false
    private var sleepCheckTimer: Timer?
    /// The equaliser's own engine, used only for songs already on the phone.
    private let eqEngine = EqualiserEngine()
    /// The second player a crossfade needs: the next song, sounding under the end of this one.
    private var fadePlayer: AVPlayer?
    private var fadeItem: AVPlayerItem?
    private var fadeTarget: Int?
    private var fadeTimer: Timer?
    private var fadeStartedAt: Date?
    private var eqActive = false
    private var eqClock: Timer?

    /// Settings → Sound → Data saver: ask the service for the smaller stream.
    private static var dataSaver: Bool {
        UserDefaults.standard.bool(forKey: "aether.settings.dataSaver")
    }

    /// Settings → Sound → Crossfade, in seconds: the picker's 1…6 mean 2, 4, 6, 8, 10 and 12.
    private static var crossfadeSeconds: Double {
        Double(UserDefaults.standard.integer(forKey: "aether.settings.crossfade")) * 2
    }

    /// Settings → Feel → Haptics, read at the moment of the tap.
    private static var hapticsOn: Bool {
        (UserDefaults.standard.object(forKey: "aether.settings.haptics") as? Bool) ?? true
    }
    private func feel(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard Self.hapticsOn else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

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

    // MARK: Editing the queue

    /// Puts `track` straight after the one playing, the way Android's track menu does.
    func playNext(_ track: Track) {
        guard !queue.isEmpty else {
            addToQueue(track)
            return
        }
        if let existing = queue.firstIndex(where: { $0.id == track.id }) {
            guard existing != state.trackIndex else { return }
            queue.remove(at: existing)
            if existing < state.trackIndex { state.trackIndex -= 1 }
        }
        queue.insert(track, at: min(state.trackIndex + 1, queue.count))
        objectWillChange.send()
    }

    /// Adds `track` at the end of Up Next, once: a queue that already holds it keeps one copy.
    func addToQueue(_ track: Track) {
        guard !queue.contains(where: { $0.id == track.id }) else { return }
        queue.append(track)
        objectWillChange.send()
    }

    /// Takes a song out of Up Next. The song playing now stays: it is what "now" means.
    func removeFromQueue(_ track: Track) {
        guard let index = queue.firstIndex(where: { $0.id == track.id }),
              index != state.trackIndex, queue.count > 1 else { return }
        queue.remove(at: index)
        if index < state.trackIndex { state.trackIndex -= 1 }
        objectWillChange.send()
    }

    // MARK: Sleep timer

    /// Android's SleepTimer: stop after a while, or after the song playing now.
    struct SleepTimerState: Equatable {
        var endsAt: Date?
        var atEndOfTrack = false
        var isOn: Bool { endsAt != nil || atEndOfTrack }
        var remaining: TimeInterval? {
            guard let endsAt else { return nil }
            return max(0, endsAt.timeIntervalSinceNow)
        }
    }

    @Published private(set) var sleepTimer = SleepTimerState()

    /// Stop in `minutes`; a new choice replaces the old one.
    func startSleepTimer(minutes: Int) {
        sleepTimer = SleepTimerState(endsAt: Date().addingTimeInterval(TimeInterval(minutes) * 60))
        startSleepClock()
        objectWillChange.send()
    }

    /// Stop when the song now playing has played out.
    func sleepAtEndOfTrack() {
        sleepTimer = SleepTimerState(endsAt: nil, atEndOfTrack: true)
        sleepCheckTimer?.invalidate()
        sleepCheckTimer = nil
        objectWillChange.send()
    }

    func cancelSleepTimer() {
        sleepTimer = SleepTimerState()
        sleepCheckTimer?.invalidate()
        sleepCheckTimer = nil
        objectWillChange.send()
    }

    /// Pause where we are and put the timer away. The queue stays.
    private func sleepTimerFired() {
        sleepTimer = SleepTimerState()
        sleepCheckTimer?.invalidate()
        sleepCheckTimer = nil
        cancelCrossfade()
        audioPlayer?.pause()
        if eqActive { eqEngine.pause() }
        if isPlaying { state.pause() }
        stopTimer()
        updateNowPlayingInfo()
        objectWillChange.send()
    }

    private func startSleepClock() {
        sleepCheckTimer?.invalidate()
        guard sleepTimer.endsAt != nil else {
            sleepCheckTimer = nil
            return
        }
        sleepCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let endsAt = self.sleepTimer.endsAt else { return }
                if Date() >= endsAt {
                    self.sleepTimerFired()
                } else {
                    self.objectWillChange.send()
                }
            }
        }
    }

    /// True when the current track is playing real audio (a resolved stream, or a file on the phone).
    var isStreaming: Bool { activeStreamID != nil }

    /// Whether AETHER has sound for this track: a YouTube Music recording it can resolve, a song
    /// already kept on the phone, or a file the listener imported.
    private func hasSound(_ track: Track) -> Bool {
        track.id.source == YTSource.source || DeviceLibrary.shared.fileURL(for: track.id.value) != nil
    }

    // MARK: Video

    /// Whether the song's pictures are drawn instead of its cover.
    @Published private(set) var showsVideo = false
    /// The pictures' shape (width over height), so the surface never stretches them.
    @Published private(set) var videoAspect = 16.0 / 9.0
    /// The player the video surface draws from: the same one that plays the sound, so the two can
    /// never drift apart.
    var surfacePlayer: AVPlayer? { audioPlayer }
    /// Only the service's songs have pictures; the demo library is cover art only.
    var canShowVideo: Bool { currentTrack.id.source == YTSource.source && activeStreamID != nil }
    /// What a portrait cover shows before any pictures have arrived.
    private static let coverAspect = 1.0

    /// The cover/pictures button: swaps between the song's pictures and its cover without losing
    /// the place in the song.
    func toggleVideo() {
        guard canShowVideo else { return }
        let turningOn = !showsVideo
        showsVideo = turningOn
        playbackError = nil
        startStream(for: currentTrack, video: turningOn, resumeAtMs: state.positionMs)
        objectWillChange.send()
    }

    /// What the player's asset must be fetched with: the service serves its streams only to the
    /// client that asked for them.
    private static func assetOptions(headers: [String: String], userAgent: String) -> [String: Any] {
        var all = headers
        all["User-Agent"] = userAgent
        guard !all.isEmpty else { return [:] }
        return ["AVURLAssetHTTPHeaderFieldsKey": all]
    }

    /// The song's sound and its silent pictures as one asset, so a single player keeps them in
    /// step: two players would drift and would have to be paused, seeked and resumed together.
    private static func joined(audio: AVURLAsset, video: AVURLAsset) async throws -> (composition: AVMutableComposition, aspect: Double) {
        guard let audioTrack = try await audio.loadTracks(withMediaType: .audio).first,
              let videoTrack = try await video.loadTracks(withMediaType: .video).first else {
            throw VideoJoinError.noTracks
        }
        let audioTime = try await audio.load(.duration)
        let videoTime = try await video.load(.duration)
        let composition = AVMutableComposition()
        let sound = composition.addMutableTrack(withMediaType: .audio,
                                               preferredTrackID: kCMPersistentTrackID_Invalid)
        let pictures = composition.addMutableTrack(withMediaType: .video,
                                                  preferredTrackID: kCMPersistentTrackID_Invalid)
        try sound?.insertTimeRange(CMTimeRange(start: .zero, duration: audioTime), of: audioTrack, at: .zero)
        try pictures?.insertTimeRange(CMTimeRange(start: .zero, duration: videoTime), of: videoTrack, at: .zero)
        let transform = try await videoTrack.load(.preferredTransform)
        pictures?.preferredTransform = transform
        let natural = try await videoTrack.load(.naturalSize)
        let shown = natural.applying(transform)
        let aspect = shown.height > 0 ? Double(abs(shown.width / shown.height)) : 16.0 / 9.0
        return (composition, aspect)
    }

    private enum VideoJoinError: Error { case noTracks }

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
             openStreams: hasSound(track))
    }

    func play(queue newQueue: [Track], startAt index: Int, openStreams: Bool = true) {
        guard !newQueue.isEmpty else { return }
        streamTask?.cancel()
        streamTask = nil
        clearAudioPlayer()
        queue = newQueue
        state.trackIndex = min(max(index, 0), newQueue.count - 1)
        currentTrack = newQueue[state.trackIndex]
        ListeningStats.shared.count(currentTrack)
        state.positionMs = 0
        state.durationMsForProgress = currentTrack.durationMs
        playbackError = nil
        retriedStreamIDs.removeAll()
        consecutiveFailures = 0
        if openStreams && hasSound(currentTrack) {
            state.status = .loading
            startStream(for: currentTrack, video: showsVideo)
        } else {
            activeStreamID = nil
            showsVideo = false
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
        feel(.soft)
        if eqActive {
            if isPlaying {
                eqEngine.pause()
                state.pause()
            } else {
                if state.status == .ended || state.positionMs >= (state.durationMsForProgress ?? Int64.max) {
                    eqEngine.seek(to: 0)
                    state.positionMs = 0
                }
                eqEngine.play()
                state.status = .playing
            }
            updateNowPlayingInfo()
            objectWillChange.send()
            return
        }
        if let audioPlayer, activeStreamID != nil {
            if isPlaying {
                cancelCrossfade()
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
        feel(.light)
        advance(by: 1)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        feel(.light)
        if state.positionMs > 3_000 {
            seek(toMs: 0)
            return
        }
        if state.shuffle && queue.count > 1 {
            let candidates = queue.indices.filter { $0 != state.trackIndex }
            if let pick = candidates.randomElement() {
                play(queue: queue, startAt: pick, openStreams: hasSound(queue[pick]))
                return
            }
        }
        advance(by: -1)
    }

    private func advance(by delta: Int) {
        guard !queue.isEmpty else { return }
        if delta > 0, state.trackIndex == queue.count - 1, state.repeatMode == .off {
            if eqActive { eqEngine.pause() } else if let audioPlayer { audioPlayer.pause() } else { stopTimer() }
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
        play(queue: queue, startAt: nextIndex, openStreams: hasSound(queue[nextIndex]))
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
        if eqActive {
            eqEngine.seek(to: Double(position) / 1000)
        }
        cancelCrossfade()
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

    /// - Parameters:
    ///   - video: whether the song's pictures are wanted too. They are silent on the service, so
    ///     they are joined to the audio by a composition and one player keeps the two in step.
    ///   - resumeAtMs: where playback carries on (switching between the cover and the pictures).
    func startStream(for track: Track, video: Bool = false, resumeAtMs: Int64 = 0) {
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
                let stream: YouTubeAudioStream
                if let file = DeviceLibrary.shared.fileURL(for: track.id.value) {
                    // Kept or imported: the file is the source, so it plays with no network at all.
                    stream = YouTubeAudioStream(url: file, mimeType: "audio/mp4", bitrate: 0,
                                                userAgent: "", headers: [:], expiresAtMs: nil)
                } else {
                    stream = try await self.streamResolver.resolve(videoID: videoId, efficient: Self.dataSaver)
                }
                guard !Task.isCancelled, self.taskToken == token, self.activeStreamID == videoId else { return }
                // A file with the equaliser on goes through AVAudioEngine; anything else, or the
                // engine refusing it, takes the ordinary player below.
                if stream.url.isFileURL, !video, EQStore.shared.isEnabled,
                   self.startEqualised(track: track, url: stream.url, resumeAtMs: resumeAtMs) {
                    return
                }
                self.configureAudioSession()
                let audioAsset = AVURLAsset(url: stream.url,
                                            options: Self.assetOptions(headers: stream.headers,
                                                                       userAgent: stream.userAgent))
                var asset: AVAsset = audioAsset
                var aspect = Self.coverAspect
                if video {
                    do {
                        let pictures = try await self.streamResolver.resolveVideo(videoID: videoId)
                        let videoAsset = AVURLAsset(url: pictures.url,
                                                    options: Self.assetOptions(headers: pictures.headers,
                                                                               userAgent: stream.userAgent))
                        let joined = try await Self.joined(audio: audioAsset, video: videoAsset)
                        asset = joined.composition
                        aspect = joined.aspect
                    } catch {
                        // The song has no pictures to show: keep the sound and say so plainly.
                        guard self.taskToken == token, self.activeStreamID == videoId else { return }
                        self.showsVideo = false
                        self.playbackError = "This song has no video to show — playing the cover."
                    }
                }
                guard !Task.isCancelled, self.taskToken == token, self.activeStreamID == videoId else { return }
                let item = AVPlayerItem(asset: asset)
                let player = self.audioPlayer ?? AVPlayer()
                player.replaceCurrentItem(with: item)
                self.audioPlayer = player
                self.attachPlaybackObservers(to: player, item: item, videoId: videoId)
                self.videoAspect = aspect
                self.isLoadingStream = false
                self.consecutiveFailures = 0
                self.state.status = .playing
                self.state.positionMs = resumeAtMs
                self.state.durationMsForProgress = track.durationMs
                if resumeAtMs > 0 {
                    // In an async context `seek` resolves to its async form, which must be awaited.
                    _ = await player.seek(to: CMTime(value: CMTimeValue(resumeAtMs), timescale: 1000),
                                          toleranceBefore: .zero, toleranceAfter: .zero)
                }
                player.play()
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
                // Refused before it ever reached the player (region, age, removed): move on.
                self.skipAfterRefusal(videoId: videoId)
            }
        }
    }

    /// The session a music player needs: `.playback` in the default mode keeps playing with the ring
    /// switch off, and leaves AirPlay and Bluetooth routes alone. `.allowAirPlay` and
    /// `.allowBluetoothA2DP` are only valid with the record categories — asking for them here makes
    /// iOS answer `paramErr` (OSStatus -50), which used to be reported as the song failing to play
    /// before a single byte of audio was fetched. A session that will not take the shape is not
    /// worth losing the song over, so this says so and carries on.
    /// A song the service will not serve must not end the queue: the message stays for a moment,
    /// then the next row plays — three times at most, so an album refused wholesale settles on the
    /// message instead of running through itself in a second.
    private func skipAfterRefusal(videoId: String) {
        guard currentTrack.id.key == videoId, !queue.isEmpty else { return }
        consecutiveFailures += 1
        guard consecutiveFailures <= 3, state.trackIndex < queue.count - 1 else { return }
        let token = taskToken
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, self.taskToken == token, self.currentTrack.id.key == videoId else { return }
            self.advance(by: 1)
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            NSLog("AETHER: audio session not configured (%@); playing anyway", error.localizedDescription)
        }
    }

    private func attachPlaybackObservers(to player: AVPlayer, item: AVPlayerItem, videoId: String) {
        let token = taskToken
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.taskToken == token, self.activeStreamID == videoId, item.status == .failed else { return }
                // What was served for this song is refused: the next walk skips it.
                Task { [resolver = self.streamResolver] in await resolver.forget(videoID: videoId) }
                let place = self.state.positionMs
                if self.retriedStreamIDs.insert(videoId).inserted {
                    // One more walk, which now skips what was refused and asks the next app.
                    self.state.status = .loading
                    self.playbackError = nil
                    self.startStream(for: self.currentTrack, video: self.showsVideo, resumeAtMs: place)
                } else {
                    self.playbackError = item.error?.localizedDescription ?? "The stream could not be decoded."
                    self.state.status = .error
                    self.skipAfterRefusal(videoId: videoId)
                }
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
                if self.state.status == .playing { ListeningStats.shared.add(0.25, to: self.currentTrack) }
                let duration = CMTimeGetSeconds(item.duration)
                if duration.isFinite && duration > 0 { self.state.durationMsForProgress = Int64(duration * 1000) }
                self.maybeCrossfade(position: ms / 1000, duration: duration)
                self.objectWillChange.send()
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.fadeTarget != nil {
                    self.promoteFade()
                    return
                }
                if self.sleepTimer.atEndOfTrack {
                    self.sleepTimerFired()
                    return
                }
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
                    if self.eqActive { self.eqEngine.pause() }
                    if self.isPlaying { self.state.pause() }
                case .ended:
                    let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    if AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume),
                       self.activeStreamID != nil {
                        if self.eqActive { self.eqEngine.play() } else { self.audioPlayer?.play() }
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
              let url = URL(string: raw), url.scheme == "https" || url.scheme == "file" else { return }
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

    // MARK: Crossfade

    /// Where the queue goes next, the same way `advance` decides it, or nil at the end.
    private func nextQueueIndex() -> Int? {
        guard queue.count > 1 else { return nil }
        if state.shuffle {
            return queue.indices.filter { $0 != state.trackIndex }.randomElement()
        }
        let next = state.trackIndex + 1
        if next < queue.count { return next }
        return state.repeatMode == .all ? 0 : nil
    }

    /// Starts the next song under the end of this one, when Settings asks for a crossfade and
    /// there is somewhere to go. Only the streaming player takes part: with the equaliser on,
    /// files play through AVAudioEngine, which has no second voice to fade.
    private func maybeCrossfade(position: Double, duration: Double) {
        let seconds = Self.crossfadeSeconds
        guard seconds > 0, duration.isFinite, duration > 0,
              fadeTarget == nil, fadePlayer == nil,
              !showsVideo, !sleepTimer.atEndOfTrack, !eqActive,
              state.repeatMode != .one, state.status == .playing,
              let index = nextQueueIndex() else { return }
        let remaining = duration - position
        guard remaining > 0.4, remaining <= seconds + 0.4 else { return }
        beginCrossfade(to: index, over: min(seconds, remaining))
    }

    private func beginCrossfade(to index: Int, over seconds: Double) {
        guard queue.indices.contains(index) else { return }
        let next = queue[index]
        guard hasSound(next) else { return }
        fadeTarget = index
        let token = taskToken
        Task { [weak self] in
            guard let self else { return }
            let stream: YouTubeAudioStream
            do {
                if let file = DeviceLibrary.shared.fileURL(for: next.id.value) {
                    stream = YouTubeAudioStream(url: file, mimeType: "audio/mp4", bitrate: 0,
                                                userAgent: "", headers: [:], expiresAtMs: nil)
                } else {
                    stream = try await self.streamResolver.resolve(videoID: next.id.key,
                                                                   efficient: Self.dataSaver)
                }
            } catch {
                if self.fadeTarget == index { self.fadeTarget = nil }
                return
            }
            guard self.taskToken == token, self.fadeTarget == index, self.audioPlayer != nil else {
                if self.fadeTarget == index { self.fadeTarget = nil }
                return
            }
            let asset = AVURLAsset(url: stream.url,
                                   options: Self.assetOptions(headers: stream.headers,
                                                              userAgent: stream.userAgent))
            let item = AVPlayerItem(asset: asset)
            let player = AVPlayer(playerItem: item)
            player.volume = 0
            self.fadePlayer = player
            self.fadeItem = item
            player.play()
            self.startFadeRamp(over: seconds)
        }
    }

    /// The blend: this song down as the next one up, over `seconds`.
    private func startFadeRamp(over seconds: Double) {
        fadeStartedAt = Date()
        fadeTimer?.invalidate()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let started = self.fadeStartedAt else { return }
                let progress = min(1, max(0, Date().timeIntervalSince(started) / max(seconds, 0.1)))
                self.audioPlayer?.volume = Float(1 - progress)
                self.fadePlayer?.volume = Float(progress)
                if progress >= 1 { self.promoteFade() }
            }
        }
    }

    /// Hands playback over to the song that was fading in, keeping where it has reached, so the
    /// queue, the lock screen and the counters all move to it.
    private func promoteFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        fadeStartedAt = nil
        guard let incoming = fadePlayer, let item = fadeItem, let index = fadeTarget,
              queue.indices.contains(index) else {
            cancelCrossfade()
            return
        }
        fadePlayer = nil
        fadeItem = nil
        fadeTarget = nil

        if let timeObserver, let audioPlayer { audioPlayer.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        itemStatusObservation = nil
        timeControlObservation = nil
        audioPlayer?.pause()
        audioPlayer?.volume = 1

        audioPlayer = incoming
        incoming.volume = 1
        let track = queue[index]
        state.trackIndex = index
        currentTrack = track
        showsVideo = false
        activeStreamID = track.id.key
        isLoadingStream = false
        state.status = .playing
        state.positionMs = 0
        state.durationMsForProgress = track.durationMs
        ListeningStats.shared.count(track)
        attachPlaybackObservers(to: incoming, item: item, videoId: track.id.key)
        updateNowPlayingInfo()
        objectWillChange.send()
    }

    /// Puts the blend away: the next song stops, this one comes back to full.
    private func cancelCrossfade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        fadeStartedAt = nil
        fadeTarget = nil
        fadePlayer?.pause()
        fadePlayer = nil
        fadeItem = nil
        audioPlayer?.volume = 1
    }

    // MARK: Equaliser (songs on the phone)

    /// True when the song playing now is going through the equaliser's engine.
    var isEqualised: Bool { eqActive }

    /// Starts a file through AVAudioEngine and its tuning. Returns false when the engine will not
    /// take it, so the ordinary player handles the same file instead.
    private func startEqualised(track: Track, url: URL, resumeAtMs: Int64) -> Bool {
        do {
            try eqEngine.load(url: url, profile: EQStore.shared.profile)
            eqEngine.onFinish = { [weak self] in self?.equalisedDidFinish() }
            if resumeAtMs > 0 { eqEngine.seek(to: Double(resumeAtMs) / 1000) }
            eqActive = true
            eqEngine.play()
            isLoadingStream = false
            consecutiveFailures = 0
            state.status = .playing
            state.positionMs = resumeAtMs
            state.durationMsForProgress = eqEngine.duration > 0
                ? Int64(eqEngine.duration * 1000)
                : track.durationMs
            startEQClock()
            updateNowPlayingInfo()
            objectWillChange.send()
            return true
        } catch {
            NSLog("AETHER: the equaliser could not start (%@); playing the file directly",
                  error.localizedDescription)
            eqActive = false
            return false
        }
    }

    private func startEQClock() {
        eqClock?.invalidate()
        eqClock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.eqActive else { return }
                self.state.positionMs = Int64(max(0, self.eqEngine.currentTime) * 1000)
                if self.state.status == .playing { ListeningStats.shared.add(0.25, to: self.currentTrack) }
                self.objectWillChange.send()
            }
        }
    }

    private func stopEqualised() {
        eqClock?.invalidate()
        eqClock = nil
        guard eqActive else { return }
        eqActive = false
        eqEngine.stop()
    }

    /// A file has played out, through the equaliser: the same walk the ordinary player takes.
    private func equalisedDidFinish() {
        if sleepTimer.atEndOfTrack {
            sleepTimerFired()
            return
        }
        if state.repeatMode == .one {
            seek(toMs: 0)
            eqEngine.play()
        } else {
            advance(by: 1)
        }
    }

    /// Settings turned the equaliser on or off, or chose another tuning: the song now playing
    /// starts again where it is, so the change is heard now rather than from the next song.
    func equaliserChanged() {
        if eqActive, EQStore.shared.isEnabled {
            eqEngine.apply(EQStore.shared.profile)
            return
        }
        guard isStreaming, !showsVideo else { return }
        startStream(for: currentTrack, video: false, resumeAtMs: state.positionMs)
    }

    private func clearAudioPlayer() {
        stopTimer()
        stopEqualised()
        cancelCrossfade()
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
                if self.state.status == .playing { ListeningStats.shared.add(0.25, to: self.currentTrack) }
                let ended = self.state.tick(dtMs: 250, durationMs: self.currentTrack.durationMs)
                if ended, self.sleepTimer.atEndOfTrack {
                    self.sleepTimerFired()
                    return
                }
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
        sleepCheckTimer?.invalidate()
        eqClock?.invalidate()
        fadeTimer?.invalidate()
        fadePlayer?.pause()
        if let timeObserver, let audioPlayer { audioPlayer.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }
}
