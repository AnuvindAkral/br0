import Foundation
import Security

enum AssistantCredentials {
    private static let service = "Saytuck.Assistant.ProviderKey"

    static func read(configuration: AssistantConfiguration) throws -> String? {
        if configuration.provider == .apple { return nil }
        var query = try keyQuery(configuration)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw CredentialError.status(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw CredentialError.invalidData
        }
        return value
    }

    static func save(_ key: String, configuration: AssistantConfiguration) throws {
        guard configuration.provider != .apple else { return }
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { try delete(configuration: configuration); return }
        guard !value.contains("\n"), !value.contains("\r") else { throw AssistantClientError.invalidAPIKey }
        let query = try keyQuery(configuration)
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8),
                                         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw CredentialError.status(updated) }
        let status = SecItemAdd(query.merging(attributes, uniquingKeysWith: { _, new in new }) as CFDictionary, nil)
        guard status == errSecSuccess else { throw CredentialError.status(status) }
    }

    static func delete(configuration: AssistantConfiguration) throws {
        if configuration.provider == .apple { return }
        let status = SecItemDelete(try keyQuery(configuration) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialError.status(status) }
    }

    // Scope a key to the chosen provider, origin, and API path, never conversation content.
    static func account(configuration: AssistantConfiguration) throws -> String {
        let url = try configuration.endpointURL()
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let scheme = parts.scheme!.lowercased()
        let host = parts.host!.lowercased()
        let port = parts.port ?? (scheme == "https" ? 443 : 80)
        let path = parts.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(configuration.provider.rawValue)|\(scheme)://\(host):\(port)/\(path)"
    }

    private static func keyQuery(_ configuration: AssistantConfiguration) throws -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: try account(configuration: configuration)]
    }

    enum CredentialError: LocalizedError {
        case status(OSStatus), invalidData
        var errorDescription: String? {
            switch self {
            case .status(let status): "Couldn’t access the provider key in Keychain (code \(status))."
            case .invalidData: "The saved provider key could not be read. Save it again in Settings."
            }
        }
    }
}
