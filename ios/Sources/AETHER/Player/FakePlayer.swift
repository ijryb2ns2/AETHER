// FakePlayer.swift — AETHER (iOS)
// Fake player for the UI-validation stage: no audio, no AVFoundation playback
// yet (real playback is a later phase). A timer advances position while playing.
// GPL-3.0 — AETHER.

import Foundation
import Combine

final class FakePlayer: ObservableObject {
    @Published var state = PlaybackState()
    @Published var currentTrack: Track
    let tracks: [Track]
    private var timer: Timer?

    init(tracks: [Track] = FakeLibrary.tracks) {
        self.tracks = tracks
        self.currentTrack = tracks.first ?? Track(
            id: .of(source: "fake", key: "empty"), title: "Nothing", artists: [])
        state.durationMsForProgress = currentTrack.durationMs
    }

    var isPlaying: Bool { state.status == .playing }
    var progress: Double { state.progress }

    func play(track: Track) {
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) {
            state.trackIndex = idx
        }
        currentTrack = track
        state.durationMsForProgress = track.durationMs
        state.positionMs = 0
        state.play(tracks: tracks)
        startTimer()
    }
    func toggle() {
        state.toggle(tracks: tracks)
        isPlaying ? startTimer() : stopTimer()
    }
    func next() {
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
        state.previous(tracks: tracks)
        currentTrack = tracks[state.trackIndex]
        state.durationMsForProgress = currentTrack.durationMs
        startTimer()
    }
    func seek(fraction: Double) {
        guard let d = currentTrack.durationMs else { return }
        state.seek(toMs: Int64(Double(d) * fraction), durationMs: d)
    }
    func toggleShuffle() { state.shuffle.toggle() }
    func cycleRepeat() {
        state.repeatMode = state.repeatMode == .off ? .all : (state.repeatMode == .all ? .one : .off)
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let ended = self.state.tick(dtMs: 250, durationMs: self.currentTrack.durationMs)
            if ended {
                if self.state.repeatMode == .one {
                    self.state.status = .playing
                } else {
                    self.next()
                }
            }
            self.objectWillChange.send()
        }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }
    deinit { stopTimer() }
}
