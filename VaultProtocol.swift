import Foundation

@objc(GitPulseVaultProtocol) protocol VaultProtocol {
    func execute(_ operation:String, value:Data?, reply:@escaping (Int32,Data?) -> Void)
}

let vaultID = "dk.direhawks.GitPulse.Vault"

func peerRequirement(_ identifier:String) -> String? {
    guard let hash = Bundle.main.object(forInfoDictionaryKey:"GitPulseLeaf") as? String,
          hash.range(of:"^[A-F0-9]{40}$",options:.regularExpression) != nil else { return nil }
    return "identifier \"\(identifier)\" and certificate leaf = H\"\(hash)\""
}
