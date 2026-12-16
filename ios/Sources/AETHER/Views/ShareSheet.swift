// ShareSheet.swift — AETHER (iOS)
// The system share sheet, for a file AETHER has just written (a playlist taken out of the app).
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
