import Foundation
import Security

enum Vault {
    static let query: [String:Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dk.direhawks.GitPulse",
        kSecAttrAccount as String: "github.com"
    ]
    @discardableResult
    static func call(_ operation:String, _ value:Data? = nil) throws -> Data? {
        guard let requirement = peerRequirement(vaultID) else { throw Problem("GitPulse mangler en gyldig signatur.") }
        let connection = NSXPCConnection(serviceName:vaultID)
        connection.setCodeSigningRequirement(requirement)
        connection.remoteObjectInterface = NSXPCInterface(with:VaultProtocol.self)
        connection.resume()
        defer { connection.invalidate() }
        var status = errSecInternalComponent
        var data:Data?
        let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler { error in
            NSLog("GitPulse Vault XPC error %ld",(error as NSError).code)
        }
        guard let vault = proxy as? VaultProtocol else { throw Problem("Ingen forbindelse til Nøglering.") }
        vault.execute(operation,value:value) { result,bytes in status = result; data = bytes }
        if status == errSecItemNotFound && (operation == "read" || operation == "remove") { return nil }
        if operation == "probe", let data { print("Vault test phase",String(decoding:data,as:UTF8.self)) }
        guard status == errSecSuccess else { throw Problem("Nøglering kunne ikke tilgås (\(status)).") }
        return data
    }

    static func read() throws -> Credentials? {
        if let data = try call("read") { return try Credentials.stored(data) }
        // Only the original app reads the legacy item, once, before verified migration.
        var q = query
        q[kSecReturnData as String] = true
        var item:CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw Problem("Kunne ikke åbne Nøglering (\(status)).")
        }
        let credentials = try Credentials.stored(data)
        try save(credentials)
        return credentials
    }

    static func save(_ token:Credentials) throws {
        let data = try JSONEncoder().encode(token)
        try call("save",data)
        guard try call("read") == data else { throw Problem("Login kunne ikke bekræftes i Nøglering.") }
        try removeLegacy()
    }

    private static func removeLegacy() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Det tidligere login kunne ikke fjernes fra Nøglering.")
        }
    }

    static func remove() throws {
        try removeLegacy()
        try call("remove")
    }
}
