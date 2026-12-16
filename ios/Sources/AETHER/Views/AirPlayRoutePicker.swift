// AirPlayRoutePicker.swift — AETHER (iOS)
// Android's output picker, in iOS terms: the system's own route button, so the sound can
// leave for AirPlay, a Bluetooth speaker or wired headphones without leaving the player.
// GPL-3.0 — AETHER.

import MediaPlayer
import SwiftUI
import UIKit

/// The system route button alone (no volume slider), sized to sit with the player's controls.
struct AirPlayRoutePicker: UIViewRepresentable {
    var tint: UIColor = .white

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsVolumeSlider = false
        view.showsRouteButton = true
        view.tintColor = tint
        // The system draws its own button; this only has to not run off the row.
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        view.tintColor = tint
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MPVolumeView, context: Context) -> CGSize? {
        CGSize(width: 30, height: 26)
    }
}
