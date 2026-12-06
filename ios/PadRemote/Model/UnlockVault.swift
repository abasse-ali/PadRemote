import Foundation
import LocalAuthentication
import Security

/// Code PIN Windows de chaque PC, gardé dans le trousseau de l'iPhone et protégé par Face ID.
///
/// - Lecture impossible sans Face ID (ou, à défaut, le code de l'iPhone).
/// - Jamais synchronisé avec iCloud ni restauré sur un autre appareil (…ThisDeviceOnly).
/// - Effacé automatiquement si le code de l'iPhone est désactivé (WhenPasscodeSet…).
enum UnlockVault {
    private static let service = "fr.padremote.windows-pin"

    private static func baseQuery(_ pc: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: pc,
        ]
    }

    @discardableResult
    static func save(_ secret: String, for pc: String) -> Bool {
        delete(pc)
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, &error
        ) else { return false }
        var query = baseQuery(pc)
        query[kSecAttrAccessControl as String] = access
        query[kSecValueData as String] = Data(secret.utf8)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    /// Un code est-il enregistré pour ce PC ? (sans déclencher Face ID)
    static func has(_ pc: String) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(pc)
        query[kSecReturnAttributes as String] = true
        query[kSecUseAuthenticationContext as String] = context
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Lit le code après Face ID. `completion` reçoit nil si l'utilisateur annule ou si Face ID échoue.
    static func read(_ pc: String, reason: String, completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let context = LAContext()
            context.localizedReason = reason
            var query = baseQuery(pc)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            query[kSecUseAuthenticationContext as String] = context
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            var secret: String?
            if status == errSecSuccess, let data = item as? Data {
                secret = String(data: data, encoding: .utf8)
            }
            DispatchQueue.main.async { completion(secret) }
        }
    }

    static func delete(_ pc: String) {
        SecItemDelete(baseQuery(pc) as CFDictionary)
    }
}
