// EqualiserEngine.swift — AETHER (iOS)
// A small AVAudioEngine for songs that are already on the phone: player node → equaliser unit →
// the mixer. The platform's own biquads do the filtering; AETHERCore decides which filters a
// tuning is (Equaliser.swift), so the curve drawn in Settings is the curve asked for here.
//
// The streaming player (AVPlayer) has no sample tap, so this engine is only used for files —
// kept songs and imported ones. That is stated in Settings and in ios/README.md rather than
// pretending otherwise.
// GPL-3.0 — AETHER.

import AVFoundation
import Combine
import Foundation

@MainActor
final class EqualiserEngine {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let unit: AVAudioUnitEQ
    private var file: AVAudioFile?
    private var startFrame: AVAudioFramePosition = 0
    private var generation = 0
    private(set) var isPlaying = false

    /// Called when the file has played to its end (never for a stop or a seek).
    var onFinish: (() -> Void)?

    init(bands: Int = 8) {
        unit = AVAudioUnitEQ(numberOfBands: bands)
        engine.attach(node)
        engine.attach(unit)
        for band in unit.bands {
            band.bypass = true
            band.filterType = .parametric
            band.bandwidth = 1
            band.gain = 0
        }
    }

    // MARK: Loading

    /// Opens `url`, wires the graph for its own sample rate, and asks it to play.
    func load(url: URL, profile: EQProfile, volume: Float = 1) throws {
        let opened = try AVAudioFile(forReading: url)
        stop()
        file = opened
        startFrame = 0
        engine.stop()
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(unit)
        let format = opened.processingFormat
        engine.connect(node, to: unit, format: format)
        engine.connect(unit, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
        apply(profile)
        engine.prepare()
        try engine.start()
    }

    /// The tuning in force. A change while a song plays is heard at once.
    func apply(_ profile: EQProfile) {
        for (index, band) in unit.bands.enumerated() {
            guard index < profile.filters.count else {
                band.bypass = true
                continue
            }
            let filter = profile.filters[index]
            band.bypass = false
            band.frequency = Float(min(max(filter.hz, 20), 20_000))
            band.gain = Float(min(max(filter.gainDb, -24), 24))
            switch filter.shape {
            case .peak:
                band.filterType = .parametric
                band.bandwidth = Float(EQMath.bandwidthOctaves(q: filter.q))
            case .lowShelf:
                band.filterType = .lowShelf
            case .highShelf:
                band.filterType = .highShelf
            case .lowPass:
                band.filterType = .lowPass
            case .highPass:
                band.filterType = .highPass
            }
        }
    }

    func setVolume(_ volume: Float) {
        engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
    }

    // MARK: Transport

    func play() {
        guard let file, !isPlaying else { return }
        schedule(from: startFrame)
        node.play()
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        startFrame = frame(at: startFrame)
        generation += 1
        isPlaying = false
        node.stop()
    }

    func seek(to seconds: Double) {
        guard let file else { return }
        let rate = file.processingFormat.sampleRate
        let length = file.length
        let frame = AVAudioFramePosition((max(0, seconds) * rate).rounded())
        startFrame = min(max(0, frame), max(0, length))
        let wasPlaying = isPlaying
        generation += 1
        isPlaying = false
        node.stop()
        if wasPlaying {
            schedule(from: startFrame)
            node.play()
            isPlaying = true
        }
    }

    func stop() {
        generation += 1
        isPlaying = false
        node.stop()
        engine.stop()
        file = nil
        startFrame = 0
        onFinish = nil
    }

    // MARK: What the screen reads

    var currentTime: Double {
        guard let file else { return 0 }
        return Double(frame(at: startFrame)) / file.processingFormat.sampleRate
    }

    var duration: Double {
        guard let file else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Where playback has reached, in frames, from the node's own clock.
    private func frame(at origin: AVAudioFramePosition) -> AVAudioFramePosition {
        guard let file,
              let nodeTime = node.lastRenderTime,
              let playerTime = node.playerTime(forNodeTime: nodeTime) else { return origin }
        return origin + AVAudioFramePosition(playerTime.sampleTime)
    }

    private func schedule(from origin: AVAudioFramePosition) {
        guard let file else { return }
        let remaining = max(0, file.length - origin)
        guard remaining > 0 else { return }
        let token = generation
        node.scheduleSegment(file, startingFrame: origin, frameCount: AVAudioFrameCount(remaining),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token, self.isPlaying else { return }
                self.isPlaying = false
                self.startFrame = file.length
                self.onFinish?()
            }
        }
    }
}

/// Settings → Sound → Equaliser, kept on the phone like every other preference.
@MainActor
final class EQStore: ObservableObject {
    static let shared = EQStore()

    private let enabledKey = "aether.settings.equaliser"
    private let profileKey = "aether.settings.equaliserProfile"
    private let defaults: UserDefaults

    @Published private(set) var isEnabled: Bool
    @Published private(set) var profileID: String

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: enabledKey)
        self.profileID = defaults.string(forKey: profileKey) ?? EQTunings.flat.id
    }

    var profile: EQProfile {
        EQTunings.profile(id: profileID) ?? EQTunings.flat
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        defaults.set(on, forKey: enabledKey)
    }

    func choose(_ profile: EQProfile) {
        profileID = profile.id
        defaults.set(profile.id, forKey: profileKey)
    }
}
