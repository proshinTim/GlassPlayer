import Foundation
import Security

struct AniNetTokens: Codable {
    let token: String
    let refreshToken: String
}

/// Токены входа — в связке ключей, а не в настройках.
enum TokenStore {

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "glassplayer.aninet",
        kSecAttrAccount as String: "tokens"
    ]

    static func load() -> AniNetTokens? {
        var request = query
        request[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data
        else { return nil }
        return try? JSONDecoder().decode(AniNetTokens.self, from: data)
    }

    static func save(_ tokens: AniNetTokens?) {
        SecItemDelete(query as CFDictionary)
        guard let tokens, let data = try? JSONEncoder().encode(tokens) else { return }
        var item = query
        item[kSecValueData as String] = data
        // Прогресс уходит и при заблокированном телефоне.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
