import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if os(macOS)
if CommandLine.arguments.count == 3 {
    let a = CommandLine.arguments
    let target = URL(fileURLWithPath:a[2])
    let zip = target.deletingLastPathComponent().appendingPathComponent("test.zip")
    try Release.run("/usr/bin/ditto",["-c","-k","--keepParent",target.path,zip.path])
    let files = try Data(contentsOf:zip)
    let rebuilt = try Release(tag_name:"v"+a[1]).install(files,target:target)
    precondition(FileManager.default.fileExists(atPath:rebuilt.path))
    print("Package installation and backup OK")
    exit(0)
}

#endif
func localSources() throws -> [String:Data] {
    let names = try FileManager.default.contentsOfDirectory(atPath:".").filter { $0.hasSuffix(".swift") }
    var files:[String:Data] = [:]
    for name in names + ["VERSION","Icon.png","assemble.sh","Fonts/OFL.txt","Fonts/Poppins-Bold.ttf"] {
        files[name] = try Data(contentsOf:URL(fileURLWithPath:name))
    }
    return files
}
func selfTest() throws {
    let empty: Fleet = try GitHub.decode(Data(#"{"runners":[]}"#.utf8))
    precondition(empty.runners.isEmpty)
    let fleet: Fleet = try GitHub.decode(Data(#"{"runners":[{"id":7,"name":"Linux","status":"online","busy":true},{"id":9,"name":"Mac","status":"offline","busy":false}]}"#.utf8))
    precondition(fleet.runners.filter(\.online).count == 1)
    let jobs: Jobs = try GitHub.decode(Data(#"{"jobs":[{"id":3,"name":"Test","html_url":"https://github.com","status":"completed","started_at":"2026-01-01T10:00:00Z","completed_at":"2026-01-01T10:01:04Z"}]}"#.utf8))
    precondition(jobs.jobs[0].seconds == 64)
    let grant: Grant = try GitHub.decode(Data(#"{"error":"slow_down","interval":10}"#.utf8))
    precondition(grant.error == "slow_down" && grant.interval == 10)
    let runs: Runs = try GitHub.decode(Data(#"{"workflow_runs":[{"id":2,"html_url":"https://github.com","status":"completed","conclusion":"failure","updated_at":"2026-01-01T10:00:00Z"}]}"#.utf8))
    precondition(runs.workflow_runs[0].failed && !runs.workflow_runs[0].active)
    print("GitPulse model checks passed")
}
try selfTest()

func loginTests() throws {
    let path = "https://github.com/login/oauth/access_token"
    let req = try GitHub.makeRequest(path,method:"POST",body:["client_id":"test","grant_type":"urn:ietf:params:oauth:grant-type:device_code","device_code":"a+b="])
    precondition(req.value(forHTTPHeaderField:"Content-Type") == "application/x-www-form-urlencoded")
    precondition(String(decoding:req.httpBody!,as:UTF8.self) == "client_id=test&device_code=a%2Bb%3D&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code")
    let start = try GitHub.makeRequest("https://github.com/login/device/code",method:"POST",body:GitHub.deviceParameters("test"))
    precondition(String(decoding:start.httpBody!,as:UTF8.self) == "client_id=test&scope=repo%20offline_access")
    let merge = try GitHub.makeRequest("https://api.github.com/repos/a/b/pulls/1/merge",token:"example",method:"PUT",body:["sha":"test"])
    precondition(merge.value(forHTTPHeaderField:"Content-Type") == "application/json")
    for status in [200,400] {
        let http = HTTPURLResponse(url:req.url!,statusCode:status,httpVersion:nil,headerFields:nil)!
        for reason in ["authorization_pending","slow_down","device_flow_disabled","incorrect_client_credentials","access_denied","expired_token"] {
            let data = try JSONSerialization.data(withJSONObject:["error":reason])
            let retry = ["authorization_pending","slow_down"].contains(reason)
            do {
                let reply:Grant = try GitHub.decode(GitHub.checked(data,http,oauth:true))
                precondition(retry && reply.error == reason)
            } catch is Problem { precondition(!retry) }
        }
        if status == 400 {
            let pending = Data(#"{"error":"authorization_pending"}"#.utf8)
            let rest = try? GitHub.checked(pending,http,oauth:false)
            precondition(rest == nil)
        }
    }
    print("Device flow regression checks passed")
}
try loginTests()

func activityTests() throws {
    func sample(_ state:String) throws -> Pull {
        let json = """
        {"number":4,"title":"Test","url":"https://github.com","headRefOid":"abc","headRefName":"topic","baseRefName":"main","isDraft":false,"updatedAt":"2026-01-01T10:00:00Z","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"\(state)","contexts":{"nodes":[],"totalCount":0}}}}]}}
        """
        return try GitHub.decode(Data(json.utf8))
    }
    let success = try sample("SUCCESS"), pending = try sample("PENDING"), failure = try sample("FAILURE")
    let mixed:[Check] = try GitHub.decode(Data(#"[{"status":"COMPLETED","conclusion":"FAILURE"},{"status":"IN_PROGRESS"},{"status":"QUEUED"},{"state":"PENDING"},{"state":"SUCCESS"},{"state":"ERROR"}]"#.utf8))
    precondition(mixed.filter(\.finished).count == 3 && success.progress == nil)
    precondition(success.summary == "All checks passed")
    precondition(pending.summary == "Waiting for checks")
    precondition(failure.summary == "Checks failed")
    precondition(Pull.menu([]) == .idle)
    precondition(Pull.menu([success]) == .ready)
    precondition(Pull.menu([success,pending]) == .waiting)
    precondition(Pull.menu([success,pending,failure]) == .failed)
    let release = Release(tag_name:"v1.10")
    precondition(release.newer(than:"1.2") && !release.newer(than:"1.10"))
    precondition(!Release(tag_name:"v1.10/../test").newer(than:"1.2"))
    let build = Release.Builds.Build(id:5,head_sha:"abc",event:"push",path:".github/workflows/mac.yml",head_branch:"main",conclusion:"success")
    precondition(build.matches("abc") && !build.matches("def"))
    var files = try localSources()
    let entries = files.map { Release.Tree.Entry(path:$0.key,type:"blob",mode:"100644",sha:String(repeating:"c",count:40),size:$0.value.count) }
    let inputs = try Release.Tree(truncated:false,tree:entries).inputs()
    precondition(inputs.count == files.count)
    let link = Release.Tree.Entry(path:"Extra.swift",type:"blob",mode:"120000",sha:String(repeating:"a",count:40),size:5)
    do { _ = try Release.Tree(truncated:false,tree:entries+[link]).inputs(); fatalError() } catch is Problem {}
    let digest = try Release.digest(files)
    if let expected = ProcessInfo.processInfo.environment["EXPECTED_SOURCE_SHA"] { precondition(expected == digest) }
    let job = Job(id:1,name:"GitPulse v1.10 sha256:"+digest,html_url:"",status:"completed",steps:nil,runner_name:nil,conclusion:"success",started_at:nil,completed_at:nil)
    let bytes = Data("test package".utf8)
    let checksum = try Release.hash(bytes)
    let binary = Job(id:2,name:"GitPulse v1.10 zip-sha256:"+checksum,html_url:"",status:"completed",steps:nil,runner_name:nil,conclusion:"success",started_at:nil,completed_at:nil)
    _ = try release.verifiedPackage(bytes,jobs:[binary])
    do { _ = try release.verifiedPackage(bytes+Data([0]),jobs:[binary]); fatalError() } catch is Problem {}
    files["App.swift"] = Data("modified".utf8)
    let changed = try Release.digest(files)
    precondition(release.publication([job],digest:"sha256:"+digest) && !release.publication([job],digest:"sha256:"+changed))
    print("PR signals and update checks passed")
}
try activityTests()
if let token = ProcessInfo.processInfo.environment["GITPULSE_CI_READ_TOKEN"], !token.isEmpty {
    let client = GitHub(token:token)
    let project = "direhawks/gitpulse"
    let open = try await client.pullList(project,merged:false)
    if let number = ProcessInfo.processInfo.environment["GITPULSE_PR"], let id = Int(number) {
        precondition(open.contains { $0.number == id }, "Release PR missing from overview")
        print("PR #\(id) visible through the overview query")
    }
    let history = try await client.pullList(project,merged:true)
    precondition(history.count <= 10)
    let workflows:Runs = try await client.get("/repos/"+project+"/actions/runs?per_page=10")
    precondition(workflows.workflow_runs.count <= 10)
    if let latest = workflows.workflow_runs.first {
        _ = try await client.jobList("/repos/"+project+"/actions/runs/"+String(latest.id))
    }
    if let sha = ProcessInfo.processInfo.environment["GITPULSE_PR_HEAD"] {
        let version:Release.Blob = try await client.get(Release.repo+"/contents/VERSION?ref="+sha)
        let received = try version.bytes()
        let files = try localSources()
        precondition(received == files["VERSION"])
        let remote:Release.Tree = try await client.get(Release.repo+"/git/trees/"+sha+"?recursive=1")
        let entries = try remote.inputs()
        precondition(Set(entries.map(\.path)) == Set(files.keys))
        let file = entries.first { $0.path == "App.swift" }!
        let blob:Release.Blob = try await client.get(Release.repo+"/git/blobs/"+file.sha)
        let data = try blob.bytes()
        precondition(data == files[file.path])
    }
    print("GitHub read-only API checks passed")
}
let startTime = Date(timeIntervalSince1970:0)
let endTime = startTime.addingTimeInterval(65)
let later = startTime.addingTimeInterval(3672)
precondition(Check.elapsed(start:startTime,end:nil,active:true,now:later) == "1:01:12")
precondition(Check.elapsed(start:startTime,end:endTime,active:false,now:later) == "01:05")
precondition(Check.elapsed(start:startTime,end:nil,active:false,now:later) == "–")

let recent = try await GitHub.latestRuns { page in
    precondition(page <= 2)
    return Runs(workflow_runs:(0..<100).map { index in
        let n = (page-1)*100+index
        return Run(id:n,name:nil,html_url:"",status:n == 0 ? "in_progress" : "completed",
                   conclusion:n == 0 ? nil : (n < 99 ? "skipped" : "failure"),
                   head_branch:nil,updated_at:Date(),workflow_id:nil,display_title:nil,event:nil,created_at:nil)
    })
}
precondition(recent.map(\.id) == [0]+Array(99...107))
print("Skipped runs pagination passed")

// Verify account/tab persistence, cross-repository ordering and global limits.
func historyTests() async throws {
    let suite = "GitPulse.history.test."+UUID().uuidString
    let prefs = UserDefaults(suiteName:suite)!
    defer { prefs.removePersistentDomain(forName:suite) }
    let a = "example/atlas", b = "example/studio"
    let all = HistoryFilter(scope:HistoryFilter.all,limit:50)
    let one = HistoryFilter(scope:b,limit:25)
    all.save("pulls",account:"example",defaults:prefs)
    one.save("actions",account:"example",defaults:prefs)
    precondition(HistoryFilter.load("pulls",account:"example",defaults:prefs) == all)
    precondition(HistoryFilter.load("actions",account:"example",defaults:prefs) == one)
    precondition(HistoryFilter.load("pulls",account:"other",defaults:prefs) == HistoryFilter())
    precondition(all.repositories(current:a,selected:[a,b]) == [a,b])
    precondition(one.repositories(current:a,selected:[a,b]) == [b])
    precondition(one.normalized(selected:[a]) == HistoryFilter(scope:"",limit:25))
    precondition(HistoryFilter().repositories(current:a,selected:[b]) == [a])
    let now = Date()
    let cache = HistoryCache(repositories:[a,b],limit:50,items:[1,2],fetched:now)
    precondition(cache.usable(repositories:[a,b],limit:25,maxAge:10,now:now))
    precondition(!cache.usable(repositories:[a],limit:25,maxAge:10,now:now))
    precondition(!cache.usable(repositories:[a,b],limit:25,maxAge:10,now:now.addingTimeInterval(11)))

    func makeRun(_ id:Int,_ repo:String,_ skipped:Bool = false) -> Run {
        Run(id:id,name:"Test",html_url:"https://github.com/"+repo+"/actions/runs/"+String(id),status:"completed",
            conclusion:skipped ? "skipped" : "success",head_branch:"main",updated_at:now,
            workflow_id:1,display_title:nil,event:nil,created_at:Date(timeIntervalSince1970:Double(id)))
    }
    let left = (0..<80).map { makeRun($0*2,a) }
    let right = (0..<80).map { makeRun($0*2+1,b,$0 == 79) }
    for limit in HistoryFilter.limits {
        let list = GitHub.runHistory(left+right+[left.last!],limit:limit)
        precondition(list.count == limit && list.first?.id == 158 && list.last?.id == 159-limit)
        precondition(Set(list.map(\.source)) == Set([a,b]))
    }
    let paged = try await GitHub.latestRuns(limit:50) { page in
        precondition(page <= 2)
        return Runs(workflow_runs:(0..<100).map {
            let id = (page-1)*100+$0
            return makeRun(id,a,id < 90)
        })
    }
    precondition(paged.map(\.id) == Array(90..<140))

    // Simulate multiple GraphQL pages across both repositories.
    func pull(_ repo:String,_ n:Int) -> [String:Any] {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from:Date(timeIntervalSince1970:Double(n)))
        return ["number":n,"title":"Test","url":"https://github.com/"+repo+"/pull/"+String(n),
                "headRefOid":"abc","headRefName":"feature","baseRefName":"main","isDraft":false,
                "mergedAt":date,"updatedAt":date]
    }
    let ap = (0..<80).reversed().map { pull(a,$0*2) }
    let bp = (0..<80).reversed().map { pull(b,$0*2+1) }
    for limit in HistoryFilter.limits {
        var next = [a:0,b:0]
        let result = try await GitHub.pullHistory([a,b],merged:true,limit:limit) { query in
            var data = [String:Any]()
            let projects = [(a,ap),(b,bp)].filter { query.contains("name:\""+String($0.0.split(separator:"/").last!)+"\"") }
            for (i,pair) in projects.enumerated() {
                let (repo,items) = pair
                let offset = next[repo]!
                let end = min(offset+20,items.count)
                data["r"+String(i)] = ["pullRequests":["nodes":Array(items[offset..<end]),
                    "pageInfo":["endCursor":String(end),"hasNextPage":end < items.count]]]
                next[repo] = end
            }
            return try GitHub.decode(JSONSerialization.data(withJSONObject:["data":data]))
        }
        precondition(result.count == limit && result.first?.number == 159 && result.last?.number == 160-limit)
        precondition(Set(result.map(\.source)) == Set([a,b]))
    }
    print("Independent history filters, cache, pagination and global ordering OK")
}
try await historyTests()

func sessionTests() async throws {
    var recovery = LoginRecovery()
    let now = Date()
    precondition(!recovery.rejected(at:now))
    precondition(!recovery.rejected(at:now.addingTimeInterval(29)))
    precondition(recovery.rejected(at:now.addingTimeInterval(30)))
    recovery.accepted()
    precondition(!recovery.rejected(at:now.addingTimeInterval(90)))
    let expired = Data(#"{"error":"bad_refresh_token"}"#.utf8)
    let invalid = HTTPURLResponse(url:URL(string:"https://github.com/login/oauth/access_token")!,statusCode:400,httpVersion:nil,headerFields:nil)!
    do { _ = try GitHub.checked(expired,invalid,oauth:true); fatalError() } catch is Reconnect {}
    let old = try Credentials.stored(Data("legacy".utf8))
    precondition(old.access == "legacy" && !old.renewalDue)
    let grant:Grant = try GitHub.decode(Data(#"{"access_token":"new","refresh_token":"rotated","expires_in":60}"#.utf8))
    let saved = try Credentials.stored(JSONEncoder().encode(grant.credentials!))
    precondition(saved.refresh == "rotated" && saved.renewalDue)
    let req = try GitHub.makeRequest("https://api.github.com/graphql",token:"example",method:"POST",body:["query":"query {}"])
    func response(_ request:URLRequest,_ status:Int) -> (Data,URLResponse) {
        (Data(#"{"login":"example"}"#.utf8),HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:nil,headerFields:nil)!)
    }
    var paths = [String]()
    _ = try await GitHub.perform(req,read:true,oauth:false) { request in
        paths.append(request.url!.path)
        return response(request,paths.count == 1 ? 401 : 200)
    }
    precondition(paths == ["/graphql","/user","/graphql"])
    var count = 0
    do {
        _ = try await GitHub.perform(req,read:true,oauth:false) { request in
            count += 1
            return response(request,401)
        }
        fatalError()
    } catch is Reconnect { precondition(count == 2) }
    count = 0
    do {
        _ = try await GitHub.perform(req,read:false,oauth:false) { request in
            count += 1
            return response(request,401)
        }
        fatalError()
    } catch is Unauthorized { precondition(count == 1) }
    print("Session recovery and no write replay OK")
}
try await sessionTests()

#if os(macOS)
func keychainFallbackTests() throws {
    let sample = Data("session".utf8)
    for operation in ["read","save","remove"] {
        var calls = 0
        let result = try KeychainAccess.resolve(-25308,data:nil,operation:operation) {
            calls += 1
            return sample
        }
        precondition(calls == 1 && result == sample)
    }
    let missing = try KeychainAccess.resolve(-25300,data:nil,operation:"read") { fatalError() }
    precondition(missing == nil)
    do {
        _ = try KeychainAccess.resolve(-128,data:nil,operation:"read") { fatalError() }
        fatalError()
    } catch is Problem {}
    print("Keychain -25308 fallback OK, denial respected")
}
try keychainFallbackTests()

if ProcessInfo.processInfo.environment["GITPULSE_TEST_KEYCHAIN"] == "1" {
    let service = "dk.direhawks.GitPulse.test."+UUID().uuidString
    let sample = Data(UUID().uuidString.utf8)
    func fallback(_ operation:String, value:Data? = nil) throws -> Data? {
        try KeychainAccess.resolve(-25308,data:nil,operation:operation) {
            try KeychainAccess.direct(operation,value:value,service:service)
        }
    }
    _ = try fallback("save",value:sample)
    let recovered = try fallback("read")
    precondition(recovered == sample)
    // Simulate two rotations and a restart using only the isolated test keychain.
    for index in 1...2 {
        let expected = Credentials("access-\(index)",refresh:"refresh-\(index)",expires:Date().addingTimeInterval(28800))
        _ = try fallback("save",value:JSONEncoder().encode(expected))
        let restored = try Credentials.stored(fallback("read")!)
        precondition(restored.access == expected.access && restored.refresh == expected.refresh &&
                     restored.expires != nil && !restored.renewalDue)
    }
    print("Rotated credentials restored from Keychain")
    _ = try fallback("remove")
    let removed = try fallback("read")
    precondition(removed == nil)
    print("Default Keychain write/read/delete OK")
}

#endif
func pulseTests() throws {
    let checks:[Check] = try GitHub.decode(Data(#"[{"status":"COMPLETED","conclusion":"SUCCESS"},{"status":"IN_PROGRESS"},{"status":"QUEUED"},{"state":"FAILURE"},{"status":"COMPLETED","conclusion":"SKIPPED"}]"#.utf8))
    let groups = CheckGroups(checks)
    precondition(groups.running.count == 1 && groups.queued.count == 1)
    precondition(groups.failed.count == 1 && groups.completed.count == 2)
    let samples:[Check] = try GitHub.decode(Data(#"[{"name":"Build","conclusion":"SUCCESS","startedAt":"2026-01-01T00:00:00Z","completedAt":"2026-01-01T00:00:20Z"},{"name":"Build","conclusion":"SUCCESS","startedAt":"2026-01-01T00:00:00Z","completedAt":"2026-01-01T00:01:00Z"},{"name":"Build","conclusion":"SUCCESS","startedAt":"2026-01-01T00:00:00Z","completedAt":"2026-01-01T00:09:00Z"}]"#.utf8))
    precondition(TimingHistory(Array(samples.prefix(2))).medians.isEmpty)
    let length = TimingHistory(samples).medians["Build"]
    precondition(length == 60)
    let start = Date(timeIntervalSince1970:0)
    precondition(TimingHistory.clock(start:start,duration:length,now:start.addingTimeInterval(10)) == "≈ 00:50 remaining")
    precondition(TimingHistory.clock(start:start,duration:length,now:start.addingTimeInterval(65)) == "01:05 elapsed")
    print("Pulse groups and countdown OK")
}
try pulseTests()
