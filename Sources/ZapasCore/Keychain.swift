import Foundation
import Security

/// API keys. They live in the login keychain and nowhere else.
public enum Keychain {
    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.mikekorotych.zapas", kSecAttrAccount: account]
    }

    public static func read(_ account: String) -> String? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query(account).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether a key is there, without reading it.
    public static func has(_ account: String) -> Bool {
        SecItemCopyMatching(query(account).merging([kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    public static func save(_ value: String, for account: String) -> Bool {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query(account).merging([kSecValueData: data, kSecAttrLabel: "Zapas: \(account)"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    public static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
