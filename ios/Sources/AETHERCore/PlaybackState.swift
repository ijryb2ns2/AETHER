// PlaybackState.swift — AETHERCore
// Fake playback state machine, after core/model Playback.kt.
// No audio: position advances only when the UI's timer ticks. GPL-3.0 — AETHER.

import Foundation

public enum PlaybackStatus: String, Equatable, Sendable {
    case idle, loading, buffering, playing, paused, seeking, ended, error
}

public enum RepeatMode: String, Equatable, Sendable {
    case off, all, one
}

public struct PlaybackState: Equatable, Sendable {
    public var status: PlaybackStatus = .idle
    public var trackIndex: Int = 0
    public var positionMs: Int64 = 0
    public var shuffle: Bool = false
    public var repeatMode: RepeatMode = .off

    public init() {}

    public mutating func play(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        status = .playing
    }
    public mutating func pause() { if status == .playing { status = .paused } }
    public mutating func toggle(tracks: [Track]) {
        status == .playing ? pause() : play(tracks: tracks)
    }
    public mutating func seek(toMs ms: Int64, durationMs: Int64?) {
        positionMs = max(0, min(ms, durationMs ?? ms))
    }
    public mutating func next(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        trackIndex = (trackIndex + 1) % tracks.count
        positionMs = 0
        status = .playing
    }
    public mutating func previous(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        // Within 3s of the start, previous means restart (music-app convention).
        if positionMs > 3000 { positionMs = 0; return }
        trackIndex = (trackIndex - 1 + tracks.count) % tracks.count
        positionMs = 0
        status = .playing
    }
    /// Advance by `dtMs` while playing; returns true when the track ended.
    @discardableResult
    public mutating func tick(dtMs: Int64, durationMs: Int64?) -> Bool {
        guard status == .playing, let d = durationMs else { return false }
        positionMs += dtMs
        if positionMs >= d {
            if repeatMode == .one { positionMs = 0; return true }
            return true
        }
        return false
    }
    public var progress: Double {
        guard let d = durationMsForProgress, d > 0 else { return 0 }
        return min(1, max(0, Double(positionMs) / Double(d)))
    }
    // Set by the UI layer from the current track; kept out of Equatable concerns.
    public var durationMsForProgress: Int64? = nil
}
