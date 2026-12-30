import Foundation
import Security

enum Vault {
    static let legacyID = "dk.direhawks.GitPulse"
    @discardableResult
    static func call(_ operation:String, _ value:Data? = nil) throws -> Data? {
        try KeychainAccess.direct(operation,value:value,service:"dk.direhawks.GitPulse.Vault")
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
        guard try call("read") == data else { throw Problem("Could not verify credentials in Keychain.") }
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
