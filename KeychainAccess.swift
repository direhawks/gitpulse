import Foundation
import Security

enum KeychainAccess {
    static func resolve(_ status:OSStatus, data:Data?, operation:String,
                        foreground:() throws -> Data?) throws -> Data? {
        if status == errSecInteractionNotAllowed && ["read","save","remove"].contains(operation) {
            return try foreground()
        }
        if status == errSecItemNotFound && (operation == "read" || operation == "remove") { return nil }
        guard status == errSecSuccess else { throw Problem("Could not access Keychain (\(status)).") }
        return data
    }

    static func direct(_ operation:String, value:Data?, service:String, account:String = "github.com") throws -> Data? {
        let query:[String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:service,
            kSecAttrAccount as String:account
        ]
        let key = kSecValueData as String
        var attributes = query
        var result:CFTypeRef?
        var status:OSStatus
        switch operation {
        case "read":
            attributes[kSecReturnData as String] = true
            status = SecItemCopyMatching(attributes as CFDictionary,&result)
        case "save":
            guard let value, !value.isEmpty else { throw Problem("Credentials are missing.") }
            attributes[key] = value
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(attributes as CFDictionary,nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary,[key:value] as CFDictionary)
            }
        case "remove": status = SecItemDelete(query as CFDictionary)
        default: throw Problem("Unknown Keychain operation.")
        }
        if status == errSecInteractionNotAllowed {
            throw Problem("Unlock your login keychain and try again.")
        }
        if status == errSecItemNotFound && operation != "save" { return nil }
        guard status == errSecSuccess else { throw Problem("Keychain denied access (\(status)).") }
        return result as? Data
    }
}
