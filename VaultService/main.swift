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
            let sample = Data(UUID().uuidString.utf8)
            attributes[key] = sample
            let result = SecItemAdd(attributes as CFDictionary,nil)
            guard result == errSecSuccess else { reply(result,nil); return }
            attributes = query
            attributes[kSecReturnData as String] = true
            let status = SecItemCopyMatching(attributes as CFDictionary,&item)
            let removed = SecItemDelete(query as CFDictionary)
            reply(status == errSecSuccess && item as? Data == sample ? removed : errSecInternalComponent,nil)
        default: reply(errSecParam,nil)
        }
    }
}

let service = Service()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
