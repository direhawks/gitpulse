import Foundation
import Security

enum Vault {
    static let legacyID = "dk.direhawks.GitPulse"
    @discardableResult
    static func call(_ operation:String, _ value:Data? = nil) throws -> Data? {
        if Bundle.main.object(forInfoDictionaryKey:"GitPulseLeaf") == nil {
            return try KeychainAccess.direct(operation,value:value,service:vaultID)
        }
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
        return try KeychainAccess.resolve(status,data:data,operation:operation) {
            try KeychainAccess.direct(operation,value:value,service:vaultID)
        }
    }

    static func read() throws -> Credentials? {
        if let data = try call("read") { return try Credentials.stored(data) }
        // Never make restore conditional on writing a second Keychain item.
        guard let old = try KeychainAccess.direct("read",value:nil,service:legacyID) else { return nil }
        return try Credentials.stored(old)
    }

    static func save(_ token:Credentials) throws {
        let data = try JSONEncoder().encode(token)
        try call("save",data)
        guard try call("read") == data else { throw Problem("Login kunne ikke bekræftes i Nøglering.") }
        try removeLegacy()
    }

    private static func removeLegacy() throws {
        _ = try KeychainAccess.direct("remove",value:nil,service:legacyID)
    }

    static func remove() throws {
        try removeLegacy()
        try call("remove")
    }
}
