import Foundation
import Security

/// macOS Keychain storage for connection passwords, ported from veloxdb's
/// OS-keychain integration (src-tauri/src/credentials.rs).
public enum KeychainStore {
    private static let service = "dev.kakia.db.credentials"

    public static func setPassword(_ password: String, for profileId: UUID) {
        let account = profileId.uuidString
        let data = Data(password.utf8)

        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func password(for profileId: UUID) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: profileId.uuidString,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func deletePassword(for profileId: UUID) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: profileId.uuidString,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
