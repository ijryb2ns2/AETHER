// AETHERFont.swift — AETHER (iOS)
// Type roles from core/designsystem Type.kt, as SwiftUI fonts.
// Bundled OFL fonts (Pinyon Script, EB Garamond, Montserrat, JetBrains Mono)
// are registered from the app bundle at launch. GPL-3.0 — AETHER.

import SwiftUI
import CoreText

enum AETHERFont {
    static func registerBundledFonts() {
        // Resource filenames are the repository's lowercase snake_case names;
        // the registered PostScript names below are read from each TTF's name table.
        let files = ["pinyon_script", "eb_garamond", "eb_garamond_italic", "montserrat",
                     "jetbrains_mono", "cormorant_garamond", "tinos_regular", "tinos_italic"]
        for file in files {
            guard let url = Bundle.main.url(forResource: file, withExtension: "ttf") else { continue }
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        }
    }

    // PostScript names as embedded in the OFL TTFs. Fallbacks keep the app
    // usable if a font file is missing.
    static let script = "PinyonScript-Regular"
    static let serif = "EBGaramond-Regular"
    static let serifItalic = "EBGaramond-Italic"
    static let sans = "Montserrat-Thin"  // bundled file is Thin weight
    static let mono = "JetBrainsMono-Regular"

    static func monument(_ size: CGFloat = 74) -> Font {
        .custom(script, size: size)
    }
    static func display(_ size: CGFloat = 30) -> Font {
        .custom(serif, size: size)
    }
    static func headline(_ size: CGFloat = 40) -> Font {
        .custom(script, size: size)
    }
    static func body(_ size: CGFloat = 15.5) -> Font {
        .custom(serif, size: size)
    }
    static func meta(_ size: CGFloat = 13.5) -> Font {
        .custom(serif, size: size)
    }
    static func titleSmall(_ size: CGFloat = 12.5) -> Font {
        .custom(sans, size: size).weight(.semibold)
    }
    static func label(_ size: CGFloat = 10) -> Font {
        .custom(sans, size: size).weight(.medium)
    }
    static func micro(_ size: CGFloat = 7) -> Font {
        .custom(mono, size: size)
    }
}
