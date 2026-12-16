// LicenseView.swift — AETHER (iOS)
// In-app license/attribution screen (GPL-3.0 requires notices be preserved).
// Full texts live in the repo: LICENSE, third_party/NOTICES.md,
// third_party/STATUE_PHOTOS.md, third_party/MOOD_PHOTOS.md,
// third_party/licenses/. GPL-3.0 — AETHER.

import SwiftUI

struct LicenseView: View {
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 40

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 500
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center) {
                        Text("About AETHER")
                            .font(AETHERFont.monument(compact ? 36 : 48))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Spacer()
                        if showsSidebarToggle {
                            SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                        }
                    }
                    .padding(.top, compact ? 12 : 24)
                    Strapline(text: "iOS fake-data stage — no audio yet")
                    Text("AETHER is free software under the GNU General Public License v3.0. " +
                         "This iOS port is a derivative work and is distributed under the same " +
                         "GPL-3.0 terms. Corresponding source: https://github.com/GHOSTxASR/AETHER")
                        .font(AETHERFont.body(14))
                        .foregroundStyle(Ink.grey)
                    section("Fonts (SIL Open Font License 1.1)",
                            "Pinyon Script, EB Garamond, Montserrat, JetBrains Mono, " +
                            "Cormorant Garamond, Tinos — bundled under OFL 1.1. " +
                            "See third_party/licenses/OFL-*.txt in the repo.")
                    section("Statue photographs (Wikimedia Commons)",
                            "Hera, Zeus and Apollo prints are Wikimedia Commons photographs " +
                            "(CC BY-SA / CC0 / public domain as listed in " +
                            "third_party/STATUE_PHOTOS.md), cropped and made black-and-white. " +
                            "CC BY-SA works are attributed here as required.")
                    section("Icons and code (MIT / Apache-2.0)",
                            "Phosphor Icons (MIT), Kyant Backdrop (Apache-2.0) ideas, " +
                            "AutoEq (MIT) — see third_party/NOTICES.md. " +
                            "No third-party code is copied into this fake-data stage " +
                            "beyond fonts and photographs listed above.")
                    section("No tracking",
                            "This stage makes no network requests, collects no data, " +
                            "and plays no audio. It is a UI validation build.")
                }
                .padding(.horizontal, Ink.edgePadding)
                .padding(.bottom, bottomClearance)
            }
        }
        .background(Ink.black)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AETHERFont.display(20))
                .foregroundStyle(.white)
            Text(body)
                .font(AETHERFont.body(13))
                .foregroundStyle(Ink.grey)
        }
    }
}
