// ElegantClock.swift — AETHER (iOS)
// A small live clock for the Listen masthead. Uses the same Pinyon Script role
// as the Listen title and always shows a lower-case a.m./p.m. suffix.
// GPL-3.0 — AETHER.

import SwiftUI

struct ElegantClock: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let time = Self.timeFormatter.string(from: context.date)
            let period = Self.periodFormatter.string(from: context.date).lowercased()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(time)
                    .font(AETHERFont.monument(38))
                Text(period == "am" ? "a.m." : "p.m.")
                    .font(AETHERFont.monument(21))
            }
            .foregroundStyle(.white.opacity(0.94))
            .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(time) \(period == "am" ? "A M" : "P M")")
        }
        .fixedSize()
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm"
        return formatter
    }()

    private static let periodFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "a"
        return formatter
    }()
}
