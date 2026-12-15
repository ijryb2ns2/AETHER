// YTSearchFilters.swift — AETHERCore
// What a search filter selects, read from its parameters rather than its label, which comes in
// the listener's language ("Songs", "Canciones", "गाने"). Direct port of
// ytmusic/.../SearchFilters.kt: a filter's parameters are a small protobuf, base64 as the page
// sends it: `{ 2: { 17: { <kind>: 1 } } }`, then ranking hints. The kind is 1 for songs, 2 videos,
// 3 albums, 4 artists, 7 and 8 playlists, 9 episodes, 10 podcasts, 11 profiles.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import Foundation

public enum YTSearchFilters {
    public static let songsKind = 1

    /// The kind `params` select, or nil when they aren't a filter's (or can't be read). Never throws.
    public static func kindOf(_ params: String) -> Int? {
        guard let bytes = Data(base64Encoded: percentDecoded(params)) else { return nil }
        let array = [UInt8](bytes)
        guard let filter = messageField(array, number: 2) else { return nil }
        guard let kinds = messageField(filter, number: 17) else { return nil }
        return varintFields(kinds).first { $0.1 == 1 }?.0
    }

    /// The parameters selecting `kind` alone, without the ranking hints a page adds after.
    public static func encoded(_ kind: Int) -> String {
        let inner: [UInt8] = [UInt8((kind << 3) & 0xFF), 1]
        let wrapped: [UInt8] = [0x8a, 0x01, UInt8(inner.count)] + inner
        let message: [UInt8] = [0x12, UInt8(wrapped.count)] + wrapped
        return Data(message).base64EncodedString().replacingOccurrences(of: "=", with: "%3D")
    }

    /// The Songs filter among `filters`, else the Songs filter as AETHER writes it.
    public static func songs(_ filters: [YTSearchFilter]) -> String {
        filters.first { kindOf($0.params) == songsKind }?.params ?? encoded(songsKind)
    }

    /// `%3D` and its like back to their characters; nothing else touched (`+` is base64's own).
    private static func percentDecoded(_ s: String) -> String {
        if !s.contains("%") { return s }
        let chars = Array(s)
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "%", i + 2 < chars.count, let code = Int(String(chars[i + 1...i + 2]), radix: 16),
               let scalar = Unicode.Scalar(code) {
                out.append(Character(scalar))
                i += 3
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    /// The bytes of length-delimited field `number` in `message`, the first time it appears.
    private static func messageField(_ message: [UInt8], number: Int) -> [UInt8]? {
        var i = 0
        while i < message.count {
            guard let (key, afterKey) = varint(message, at: i) else { return nil }
            let field = Int(key >> 3)
            i = afterKey
            switch Int(key & 7) {
            case 0:
                guard let (_, next) = varint(message, at: i) else { return nil }
                i = next
            case 1: i += 8
            case 5: i += 4
            case 2:
                guard let (length, start) = varint(message, at: i) else { return nil }
                guard length >= 0, length <= Int64(message.count - start) else { return nil }
                let end = start + Int(length)
                if field == number { return Array(message[start..<end]) }
                i = end
            default: return nil
            }
        }
        return nil
    }

    /// Every varint field in `message`, as (number, value).
    private static func varintFields(_ message: [UInt8]) -> [(Int, Int64)] {
        var out: [(Int, Int64)] = []
        var i = 0
        scan: while i < message.count {
            guard let (key, afterKey) = varint(message, at: i) else { break scan }
            i = afterKey
            switch Int(key & 7) {
            case 0:
                guard let (value, next) = varint(message, at: i) else { break scan }
                out.append((Int(key >> 3), value))
                i = next
            case 1:
                i += 8
            case 5:
                i += 4
            case 2:
                guard let (length, start) = varint(message, at: i) else { break scan }
                guard length >= 0, length <= Int64(message.count - start) else { break scan }
                i = start + Int(length)
            default:
                break scan
            }
        }
        return out
    }

    /// A varint at `at`: its value and where the next thing starts; nil past the end.
    private static func varint(_ bytes: [UInt8], at: Int) -> (Int64, Int)? {
        var value: Int64 = 0
        var shift: Int64 = 0
        var i = at
        while i < bytes.count && shift < 64 {
            let b = Int64(bytes[i])
            value |= (b & 0x7F) << shift
            i += 1
            if b & 0x80 == 0 { return (value, i) }
            shift += 7
        }
        return nil
    }
}
