// YouTubeMusicSession.swift — session material for AETHER's YouTube Music connector.
// Cookies are held in Keychain at rest and never logged or included in error text.
// The SAPISIDHASH maths lives in AETHERCore (YouTubeMusicWebSession.parse/authorization).
// GPL-3.0 — AETHER.

import Foundation
import Security

struct YouTubeMusicSessionStore: Sendable {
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
