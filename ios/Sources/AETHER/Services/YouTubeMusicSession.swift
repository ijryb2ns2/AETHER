// YouTubeMusicSession.swift — session material for the existing AETHER YouTube Music connector.
// Cookies are held in Keychain at rest and never logged or included in error text.
// GPL-3.0 — AETHER.

import CryptoKit
import Foundation
import Security

struct YouTubeMusicWebSession {
    private let cookies: [(String, String)]
    private let apiSecret: String

    var cookieHeader: String { cookies.map { "\($0.0)=\($0.1)" }.joined(separator: "; ") }

    static func parse(_ header: String?) -> YouTubeMusicWebSession? {
        guard let header, !header.isEmpty else { return nil }
        var values: [String: String] = [:]
        for part in header.split(separator: ";") {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let name = part[..<equals].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = part[part.index(after: equals)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !value.isEmpty, !name.contains(where: \.isWhitespace) else { continue }
            values[name] = value
        }
        guard let secret = values["SAPISID"] ?? values["__Secure-3PAPISID"] ?? values["__Secure-1PAPISID"] else {
            return nil
        }
        return YouTubeMusicWebSession(cookies: values.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }, apiSecret: secret)
    }

    func authorization(nowSeconds: Int64, origin: String = "https://music.youtube.com") -> String {
        let input = Data("\(nowSeconds) \(apiSecret) \(origin)".utf8)
        let digest = Insecure.SHA1.hash(data: input)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(nowSeconds)_\(hex)"
    }
}

struct YouTubeMusicSessionStore {
    private let service = "app.aether.ios.youtube-session"
    private let account = "cookie-header"

    func load() -> YouTubeMusicWebSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let header = String(data: data, encoding: .utf8) else { return nil }
        return YouTubeMusicWebSession.parse(header)
    }

    func save(cookieHeader: String) {
        let data = Data(cookieHeader.utf8)
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    func delete() { SecItemDelete(baseQuery as CFDictionary) }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
