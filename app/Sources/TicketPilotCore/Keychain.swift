import Foundation
import Security

public enum KeychainError: Error, Equatable {
    case notFound
    case unexpected(OSStatus)
}

public enum Keychain {
    /// Reads the generic password stored under `service`. Never logs or persists it.
    public static func password(service: String) throws(KeychainError) -> String {
        guard !DebugFlags.current.skipsKeychain else { throw .notFound }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status != errSecItemNotFound else { throw .notFound }
        guard status == errSecSuccess else { throw .unexpected(status) }
        guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
            throw .unexpected(errSecDecode)
        }
        return password
    }

    /// Stores `password` as the generic password of `service` and `account`: replaces an existing
    /// item, adds one otherwise. Never logs or persists it elsewhere. `label` names the item in Keychain
    /// Access; `thisDeviceOnly` keeps it readable only while the Mac is unlocked, and out of backups.
    /// The item is made again rather than updated: an update keeps the item's access list, which names the
    /// app that made it, so another build of the app (a new version, a build from source) would have to be
    /// allowed again on the very next read. Made again, it belongs to the app that just wrote it.
    public static func setPassword(
        _ password: String,
        service: String,
        account: String,
        label: String? = nil,
        thisDeviceOnly: Bool = false
    ) throws(KeychainError) {
        guard !DebugFlags.current.skipsKeychain else { return }
        // Removes whichever account holds the item, so one stored under another account is replaced.
        let existing: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
        ]
        let deleteStatus = SecItemDelete(existing as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw .unexpected(deleteStatus)
        }
        var attributes = existing
        attributes[kSecAttrAccount] = account
        attributes[kSecValueData] = Data(password.utf8)
        if let label { attributes[kSecAttrLabel] = label }
        if thisDeviceOnly { attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly }
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw .unexpected(addStatus) }
    }

    /// Deletes the item of `service` and `account`; a missing item is not an error.
    static func deletePassword(service: String, account: String) {
        guard !DebugFlags.current.skipsKeychain else { return }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Deletes every item of `service`, whatever its account; a missing item is not an error.
    public static func deleteItems(service: String) {
        guard !DebugFlags.current.skipsKeychain else { return }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
