import Foundation
import CryptoKit

struct Release:Decodable {
    struct Asset:Decodable { let id,size:Int; let name:String; let digest:String? }
    let tag_name:String
    let assets:[Asset]
    var version:String { String(tag_name.dropFirst()) }
    var zip:Asset? { assets.first { $0.name == "GitPulse-"+version+".zip" } }
    func newer(than current:String) -> Bool {
        tag_name.range(of:"^v[0-9]+[.][0-9]+([.][0-9]+)?$",options:.regularExpression) != nil &&
        version.compare(current,options:.numeric) == .orderedDescending && zip != nil
    }
    static let path = "/repos/direhawks/gitpulse/releases"
    static func verify(_ data:Data, asset:Asset) throws {
        let digest = "sha256:"+SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        guard data.count == asset.size, digest == asset.digest else {
            throw Problem("Kontrolsummen passer ikke. Opdateringen er stoppet.")
        }
    }
    func download(_ api:GitHub) async throws -> Data {
        guard let asset = zip, asset.size > 0, asset.size < 60_000_000, asset.digest != nil else {
            throw Problem("Opdateringen mangler en gyldig fil eller kontrolsum.")
        }
        let path = "https://api.github.com"+Self.path+"/assets/"+String(asset.id)
        var req = try GitHub.makeRequest(path,token:api.token)
        req.setValue("application/octet-stream",forHTTPHeaderField:"Accept")
        var (bytes,response) = try await GitHub.session.data(for:req)
        if let redirect = response as? HTTPURLResponse, redirect.statusCode == 302,
           let location = redirect.value(forHTTPHeaderField:"Location"), let url = URL(string:location),
           url.scheme == "https", let host = url.host, host.hasSuffix(".githubusercontent.com") {
            // Signed asset URL. Never forward the OAuth header.
            (bytes,response) = try await GitHub.session.data(from:url)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Kunne ikke hente GitPulse fra GitHub.") }
        try Self.verify(bytes,asset:asset)
        return bytes
    }
    static func run(_ exe:String,_ args:[String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw Problem("GitPulse kunne ikke validere apppakken.") }
    }
    static func replace(_ data:Data, version:String, target:URL) throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app", fm.isWritableFile(atPath:parent.path),
              !target.path.hasPrefix("/Volumes/"), !target.path.contains("/AppTranslocation/") else {
            throw Problem("Flyt GitPulse til en skrivbar mappe i Programmer og start igen.")
        }
        let stage = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        defer { try? fm.removeItem(at:stage) }
        let zip = stage.appendingPathComponent("update.zip")
        try data.write(to:zip)
        try run("/usr/bin/ditto",["-x","-k",zip.path,stage.path])
        let app = stage.appendingPathComponent("GitPulse.app")
        let info = app.appendingPathComponent("Contents/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any]
        guard plist?["CFBundleIdentifier"] as? String == "dk.direhawks.GitPulse",
              plist?["CFBundleShortVersionString"] as? String == version,
              plist?["CFBundleExecutable"] as? String == "GitPulse",
              app.resolvingSymlinksInPath().path == stage.resolvingSymlinksInPath().appendingPathComponent("GitPulse.app").path
        else { throw Problem("Forkert app eller versionsnummer.") }
        try run("/usr/bin/codesign",["--verify","--strict","--deep",app.path])
        if Bundle.main.bundleIdentifier == "dk.direhawks.GitPulse" {
            guard let expected = Bundle.main.object(forInfoDictionaryKey:"GitPulseSigner") as? String,
                  plist?["GitPulseSigner"] as? String == expected else {
                throw Problem("Opdateringen har en anden signeringsidentitet.")
            }
            let prefix = stage.appendingPathComponent("leaf").path
            try run("/usr/bin/codesign",["-d","--extract-certificates="+prefix,app.path])
            let certificate = try Data(contentsOf:URL(fileURLWithPath:prefix+"0"))
            let actual = SHA256.hash(data:certificate).map { String(format:"%02x",$0) }.joined()
            guard actual == expected else { throw Problem("Signeringscertifikatet passer ikke.") }
        }
        let backup = ".GitPulse-"+UUID().uuidString+".app"
        _ = try fm.replaceItemAt(target,withItemAt:app,backupItemName:backup,options:[.usingNewMetadataOnly,.withoutDeletingBackupItem])
        return parent.appendingPathComponent(backup)
    }
}
