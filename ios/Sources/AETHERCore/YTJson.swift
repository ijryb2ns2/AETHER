// YTJson.swift — AETHERCore
// Safe navigation over YouTube Music's JSON answers, a direct port of ytmusic/.../Json.kt.
// Every answer is untrusted input whose shape changes without notice: nothing here throws,
// a missing step is nil, and parsers decide what a missing piece means.
// GPL-3.0 — AETHER (ported from GHOSTxASR/AETHER).

import CoreFoundation
import Foundation

public enum YTJson {
    private static let maxDepth = 64

    /// Parse a JSON body into Foundation's object graph ([String: Any] / [Any]), or nil.
    public static func parse(_ data: Data) -> Any? {
        (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    public static func parse(_ text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return parse(data)
    }

    /// Walk `path`: a String is an object key, an Int an array index.
    public static func at(_ value: Any?, _ path: Any...) -> Any? {
        var current: Any? = value
        for step in path {
            if let key = step as? String {
                current = (current as? [String: Any])?[key]
            } else if let index = step as? Int {
                guard let array = current as? [Any], array.indices.contains(index) else { return nil }
                current = array[index]
            } else {
                return nil
            }
            if current == nil { return nil }
        }
        return current
    }

    public static func obj(_ value: Any?) -> [String: Any]? { value as? [String: Any] }

    /// Walk `path` without its last step, returning the container and the final step, for a
    /// `[String: Any]` that must be written into. Used for building request bodies.
    public static func nest(_ root: inout [String: Any], path: [String], value: Any) {
        func write(_ object: inout [String: Any], _ steps: ArraySlice<String>) {
            guard let head = steps.first else { return }
            if steps.count == 1 {
                object[head] = value
                return
            }
            var child = object[head] as? [String: Any] ?? [:]
            write(&child, steps.dropFirst())
            object[head] = child
        }
        write(&root, path[...])
    }

    public static func arr(_ value: Any?) -> [Any] { (value as? [Any]) ?? [] }

    /// A JSON string (never a number or a boolean), like Kotlin's `JsonPrimitive.isString`.
    public static func str(_ value: Any?) -> String? { value as? String }

    public static func bool(_ value: Any?) -> Bool? {
        guard let value, let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue }
        return nil
    }

    /// A number, whether the answer sends it as a number or as a string of digits.
    public static func long(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber, !(value is String) {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            return number.int64Value
        }
        if let text = value as? String { return Int64(text) }
        return nil
    }

    public static func int(_ value: Any?) -> Int? { long(value).map { Int($0) } }

    /// The single key of a one-key wrapper object (`{"fooRenderer": {...}}`) and its value.
    public static func renderer(_ value: Any?) -> (String, [String: Any])? {
        guard let object = value as? [String: Any], let (key, raw) = object.first,
              let inner = raw as? [String: Any] else { return nil }
        return (key, inner)
    }

    /// The text runs of a formatted string (`{"runs": [...]}`), or one run made of `{"simpleText": ...}`.
    public static func runs(_ value: Any?) -> [[String: Any]] {
        guard let object = value as? [String: Any] else { return [] }
        if let raw = object["runs"] {
            return arr(raw).compactMap { $0 as? [String: Any] }
        }
        guard let simple = str(object["simpleText"]) else { return [] }
        return [["text": simple]]
    }

    /// A formatted string as plain text, or nil when it has none.
    public static func text(_ value: Any?) -> String? {
        let joined = runs(value).map { runText($0) }.joined()
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    public static func runText(_ run: [String: Any]) -> String { str(run["text"]) ?? "" }

    /// Every value stored under `key` anywhere below this element, depth first, in document order.
    public static func findAll(_ value: Any?, key: String, limit: Int = Int.max) -> [Any] {
        var found: [Any] = []
        func walk(_ element: Any?, _ depth: Int) {
            if found.count >= limit || depth > maxDepth { return }
            if let object = element as? [String: Any] {
                for (k, v) in object {
                    if k == key { found.append(v) }
                    if found.count >= limit { return }
                    walk(v, depth + 1)
                }
            } else if let array = element as? [Any] {
                for v in array { walk(v, depth + 1) }
            }
        }
        walk(value, 0)
        return found
    }

    public static func findFirst(_ value: Any?, key: String) -> Any? {
        findAll(value, key: key, limit: 1).first
    }
}
