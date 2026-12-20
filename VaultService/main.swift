import Foundation
import Security

final class Service:NSObject, NSXPCListenerDelegate, VaultProtocol {
    func listener(_ listener:NSXPCListener, shouldAcceptNewConnection connection:NSXPCConnection) -> Bool {
        guard let requirement = peerRequirement("dk.direhawks.GitPulse") else { return false }
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with:VaultProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func execute(_ operation:String, value:Data?, reply:@escaping (Int32,Data?) -> Void) {
        let query:[String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:vaultID,
            kSecAttrAccount as String:operation == "probe" ? UUID().uuidString : "github.com"
        ]
        let key = kSecValueData as String
        var item:CFTypeRef?
        var attributes = query
        switch operation {
        case "read":
            attributes[kSecReturnData as String] = true
            let status = SecItemCopyMatching(attributes as CFDictionary,&item)
            reply(status,item as? Data)
        case "save":
            guard let value, !value.isEmpty else { reply(errSecParam,nil); return }
            attributes[key] = value
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            var status = SecItemAdd(attributes as CFDictionary,nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary,[key:value] as CFDictionary)
            }
            reply(status,nil)
        case "remove": reply(SecItemDelete(query as CFDictionary),nil)
        case "probe":
            // The test runner's login keychain may be locked. Keep the probe isolated.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false) }
            catch { reply(errSecIO,nil); return }
            defer { try? FileManager.default.removeItem(at:folder) }
            let password = UUID().uuidString
            var temporary:SecKeychain?
            let created = SecKeychainCreate(folder.appendingPathComponent("probe.keychain").path,
                UInt32(password.utf8.count),password,false,nil,&temporary)
            guard created == errSecSuccess, let temporary else { reply(created,nil); return }
            defer { SecKeychainDelete(temporary) }
            let sample = Data(UUID().uuidString.utf8)
            attributes[key] = sample
            attributes[kSecUseKeychain as String] = temporary
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let result = SecItemAdd(attributes as CFDictionary,nil)
            guard result == errSecSuccess else { reply(result,Data("add".utf8)); return }
            attributes = query
            attributes[kSecMatchSearchList as String] = [temporary]
            attributes[kSecReturnData as String] = true
            let status = SecItemCopyMatching(attributes as CFDictionary,&item)
            guard status == errSecSuccess, item as? Data == sample else {
                reply(status == errSecSuccess ? errSecInternalComponent : status,Data("read".utf8)); return
            }
            reply(errSecSuccess,nil)
        default: reply(errSecParam,nil)
        }
    }
}

let service = Service()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
