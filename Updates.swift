import Foundation

struct Release:Decodable {
    let tag_name:String
    var version:String { String(tag_name.dropFirst()) }
    static let repo = "/repos/direhawks/gitpulse"
    static let path = repo+"/releases"
    static func valid(_ version:String) -> Bool {
        version.range(of:#"^[0-9]{1,6}\.[0-9]{1,6}(\.[0-9]{1,6})?\z"#,options:.regularExpression) != nil
    }
    func newer(than current:String) -> Bool {
        tag_name.hasPrefix("v") && Self.valid(version) && version.compare(current,options:.numeric) == .orderedDescending
    }
    struct Blob:Decodable {
        let content,encoding:String
        func bytes() throws -> Data {
            guard encoding == "base64", let data = Data(base64Encoded:content,options:.ignoreUnknownCharacters),
                  !data.isEmpty, data.count < 1_000_000 else { throw Problem("Invalid application file.") }
            return data
        }
    }
    static func latest(_ api:GitHub) async throws -> Release {
        let blob:Blob = try await api.get(repo+"/contents/VERSION?ref=main")
        let version = String(decoding:try blob.bytes(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        guard valid(version) else { throw Problem("Invalid version on main.") }
        return Release(tag_name:"v"+version)
    }
    struct Tree:Decodable {
        struct Entry:Decodable { let path,type,mode,sha:String; let size:Int? }
        let truncated:Bool
        let tree:[Entry]
        func inputs() throws -> [Entry] {
            let assets = Set(["VERSION","Icon.png","Fonts/OFL.txt","Fonts/Poppins-Bold.ttf","assemble.sh"])
            let files = tree.filter { assets.contains($0.path) || $0.path.range(of:#"^[A-Za-z][A-Za-z0-9_]*\.swift\z"#,options:.regularExpression) != nil }
            let names = Set(files.map(\.path))
            guard !truncated, files.count <= 80, assets.isSubset(of:names), names.contains("App.swift"),
                  Set(names.map { $0.lowercased() }).count == files.count,
                  files.allSatisfy({ $0.type == "blob" && ["100644","100755"].contains($0.mode) &&
                      (1..<1_000_000).contains($0.size ?? 0) &&
                      $0.sha.range(of:#"^[a-f0-9]{40}\z"#,options:.regularExpression) != nil }),
                  files.reduce(0, { $0 + ($1.size ?? 0) }) < 12_000_000
            else { throw Problem("GitPulse could not verify the file list.") }
            return files
        }
    }
    // Use the system SHA-256 tool on both Linux and macOS. No GitHub token in child processes.
    static func hash(_ data:Data) throws -> String {
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/shasum")
        task.arguments = ["-a","256"]
        task.environment = ["PATH":"/usr/bin:/bin","LC_ALL":"C"]
        task.standardInput = input
        task.standardOutput = output
        try task.run()
        try input.fileHandleForWriting.write(contentsOf:data)
        try input.fileHandleForWriting.close()
        task.waitUntilExit()
        let result = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        guard task.terminationStatus == 0, result.count >= 64 else { throw Problem("Could not calculate SHA-256.") }
        return String(result.prefix(64))
    }
    static func digest(_ files:[String:Data]) throws -> String {
        var manifest = ""
        for name in files.keys.sorted() { manifest += try hash(files[name]!)+"  "+name+"\n" }
        return try hash(Data(manifest.utf8))
    }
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
    func releaseBuild(_ api:GitHub) async throws -> (Int,String) {
        let repo = "/repos/direhawks/gitpulse"
        let ref:Ref = try await api.get(repo+"/git/ref/tags/"+tag_name)
        let sha = ref.object.sha
        guard ref.object.type == "commit", sha.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil
        else { throw Problem("Invalid GitPulse tag.") }
        let builds:Builds = try await api.get(repo+"/actions/workflows/mac.yml/runs?event=push&branch=main&head_sha="+sha)
        guard let build = builds.workflow_runs.first(where:{ $0.matches(sha) })
        else { throw Problem("The release has not been verified by GitHub Actions yet. Try again later.") }
        return (build.id,sha)
    }
    func sources(_ api:GitHub) async throws -> [String:Data] {
        let (build,sha) = try await releaseBuild(api)
        let jobs = try await api.jobList(Self.repo+"/actions/runs/"+String(build))
        let tree:Tree = try await api.get(Self.repo+"/git/trees/"+sha+"?recursive=1")
        var files:[String:Data] = [:]
        for file in try tree.inputs() {
            try Task.checkCancellation()
            let blob:Blob = try await api.get(Self.repo+"/git/blobs/"+file.sha)
            let data = try blob.bytes()
            guard data.count == file.size else { throw Problem("Incomplete application file.") }
            files[file.path] = data
        }
        let digest = try Self.digest(files)
        guard files["VERSION"] == Data((version+"\n").utf8), publication(jobs,digest:"sha256:"+digest) else {
            throw Problem("The source code does not match the verified release. The update has been stopped.")
        }
        return files
    }
    #if os(macOS)
    static func run(_ exe:String,_ args:[String], in directory:URL? = nil) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:exe)
        p.arguments = args
        p.currentDirectoryURL = directory
        p.environment = ["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","TMPDIR":NSTemporaryDirectory()]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw Problem("GitPulse could not validate the application bundle.") }
    }
    static func replace(version:String, target:URL, prepare:(URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app", fm.isWritableFile(atPath:parent.path),
              !target.path.hasPrefix("/Volumes/"), !target.path.contains("/AppTranslocation/") else {
            throw Problem("Move GitPulse to a writable Applications folder and try again.")
        }
        let stage = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        defer { try? fm.removeItem(at:stage) }
        try prepare(stage)
        let app = stage.appendingPathComponent("GitPulse.app")
        let info = app.appendingPathComponent("Contents/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any]
        guard plist?["CFBundleIdentifier"] as? String == "dk.direhawks.GitPulse",
              plist?["CFBundleShortVersionString"] as? String == version,
              plist?["CFBundleExecutable"] as? String == "GitPulse",
              app.resolvingSymlinksInPath().path == stage.resolvingSymlinksInPath().appendingPathComponent("GitPulse.app").path
        else { throw Problem("Incorrect application or version number.") }
        try run("/usr/bin/codesign",["--verify","--strict","--deep",app.path])
        try run(app.appendingPathComponent("Contents/MacOS/GitPulse").path,["--smoke-test"])
        let backup = ".GitPulse-"+UUID().uuidString+".app"
        _ = try fm.replaceItemAt(target,withItemAt:app,backupItemName:backup,options:[.usingNewMetadataOnly,.withoutDeletingBackupItem])
        return parent.appendingPathComponent(backup)
    }
    func install(_ files:[String:Data],target:URL) throws -> URL {
        let builder = target.appendingPathComponent("Contents/Resources/assemble.sh")
        do { try Self.run("/usr/bin/xcrun",["--find","swiftc"]) }
        catch { throw Problem("Install Apple's Command Line Tools with xcode-select --install in Terminal, then try again.") }
        return try Self.replace(version:version,target:target) { stage in
            let source = stage.appendingPathComponent("source")
            try FileManager.default.createDirectory(at:source.appendingPathComponent("Fonts"),withIntermediateDirectories:true)
            for (name,data) in files { try data.write(to:source.appendingPathComponent(name),options:.withoutOverwriting) }
            // Only run the builder shipped with the installed app.
            do { try Self.run("/bin/bash",[builder.path,stage.appendingPathComponent("GitPulse.app").path],in:source) }
            catch { throw Problem("The local build failed. Check Apple's Command Line Tools. Your app is unchanged.") }
        }
    }
    #endif
}
