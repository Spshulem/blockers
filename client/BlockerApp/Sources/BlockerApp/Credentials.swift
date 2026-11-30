import Foundation
import BlockerCore
import Security

struct Credentials: Codable, Equatable {
    let server: String
    let token: String
    let workspaceId: UUID
    let userId: UUID
    var fingerprint: String?

    var api: API { get throws { try API(base: server, token: token, fingerprint: fingerprint) } }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "local.blocker.app",
            kSecAttrAccount as String: "Blocker session"
        ]
    }

    static func load() throws -> Credentials? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError() }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        let fields: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(Self.query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(fields) { current, _ in current } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError() }
    }

    static func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError() }
    }

    private struct KeychainError: Error {}
}
