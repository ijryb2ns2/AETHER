// Romaniser.swift — AETHER (iOS)
// Android's Romaniser.kt, on the system's own transliteration: pinyin for Han, romaji for
// kana, and the standard readings for Cyrillic, Greek and the rest, then the diacritics
// taken off so the line reads in Latin letters. Settings → Romanise lyrics turns it on;
// Latin script first puts that reading above the original.
// GPL-3.0 — AETHER.

import Foundation

enum Romaniser {
    /// Romanised lines, kept: a lyric sheet asks for the same line many times a second.
    /// Only the main thread ever touches this — the views that read it all draw there.
    private static var cache: [String: String] = [:]

    /// `text` in Latin letters. A line already in Latin letters comes back untouched.
    static func latin(_ text: String) -> String {
        if let hit = cache[text] { return hit }
        let work = NSMutableString(string: text)
        CFStringTransform(work as CFMutableString, nil, kCFStringTransformToLatin, false)
        CFStringTransform(work as CFMutableString, nil, kCFStringTransformStripDiacritics, false)
        let result = (work as String).trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = result.isEmpty ? text : result
        if cache.count > 4_000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = answer
        return answer
    }

    /// Whether there is anything to romanise: a script outside the Latin alphabet's own block.
    static func needsLatin(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value > 0x2E80 }
    }
}
