import Foundation
#if os(macOS)
import CryptoKit
#endif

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
    #if os(macOS)
    static func verify(_ data:Data, asset:Asset) throws {
        let digest = "sha256:"+SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        guard data.count == asset.size, digest == asset.digest else {
            throw Problem("Kontrolsummen passer ikke. Opdateringen er stoppet.")
        }
    }
    #endif
    // Bind the archive to the successful release workflow on main, independently
    // of editable release metadata. Require the exact tag commit and digest.
    struct Ref:Decodable {
        struct Target:Decodable { let type,sha:String }
        let object:Target
    }
    struct Builds:Decodable {
        struct Build:Decodable {
            let id:Int
            let head_sha,event,path:String
            let head_branch,conclusion:String?
            func matches(_ sha:String) -> Bool {
                head_sha == sha && event == "push" && head_branch == "main" &&
                path == ".github/workflows/mac.yml" && conclusion == "success"
            }
        }
        let workflow_runs:[Build]
    }
    func publication(_ jobs:[Job], digest:String) -> Bool {
        jobs.contains { $0.conclusion == "success" && $0.name == "GitPulse "+tag_name+" "+digest }
    }
    func releaseBuild(_ api:GitHub) async throws -> Int {
        let repo = "/repos/direhawks/gitpulse"
        let ref:Ref = try await api.get(repo+"/git/ref/tags/"+tag_name)
        let sha = ref.object.sha
        guard ref.object.type == "commit", sha.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil
        else { throw Problem("Ugyldigt GitPulse-tag.") }
        let builds:Builds = try await api.get(repo+"/actions/workflows/mac.yml/runs?event=push&branch=main&head_sha="+sha)
        guard let build = builds.workflow_runs.first(where:{ $0.matches(sha) })
        else { throw Problem("Udgivelsen er endnu ikke bekræftet af GitHub Actions. Prøv igen senere.") }
        return build.id
    }
    #if os(macOS)
    func download(_ api:GitHub) async throws -> Data {
        guard let asset = zip, asset.size > 0, asset.size < 60_000_000, let digest = asset.digest else {
            throw Problem("Opdateringen mangler en gyldig fil eller kontrolsum.")
        }
        let build = try await releaseBuild(api)
        let jobs = try await api.jobList("/repos/direhawks/gitpulse/actions/runs/"+String(build))
        guard publication(jobs,digest:digest) else {
            throw Problem("ZIP-filen matcher ikke den godkendte udgivelse i GitHub Actions.")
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
        let backup = ".GitPulse-"+UUID().uuidString+".app"
        _ = try fm.replaceItemAt(target,withItemAt:app,backupItemName:backup,options:[.usingNewMetadataOnly,.withoutDeletingBackupItem])
        return parent.appendingPathComponent(backup)
    }
    #endif
}
