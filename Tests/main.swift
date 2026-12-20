import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if os(macOS)
if CommandLine.arguments.count == 4 {
    let a = CommandLine.arguments
    let backup = try Release.replace(Data(contentsOf:URL(fileURLWithPath:a[1])),version:a[2],target:URL(fileURLWithPath:a[3]))
    precondition(FileManager.default.fileExists(atPath:backup.path))
    print("ZIP replacement and backup OK")
    exit(0)
}

#endif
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
    precondition(Pull.menu([]) == .idle)
    precondition(Pull.menu([success]) == .ready)
    precondition(Pull.menu([success,pending]) == .waiting)
    precondition(Pull.menu([success,pending,failure]) == .failed)
    let asset = Release.Asset(id:1,size:3,name:"GitPulse-1.10.zip",digest:"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    let release = Release(tag_name:"v1.10",assets:[asset])
    precondition(release.newer(than:"1.2") && !release.newer(than:"1.10"))
    let build = Release.Builds.Build(id:5,head_sha:"abc",event:"push",path:".github/workflows/mac.yml",head_branch:"main",conclusion:"success")
    precondition(build.matches("abc") && !build.matches("def"))
    let job = Job(id:1,name:"GitPulse v1.10 "+asset.digest!,html_url:"",status:"completed",steps:nil,runner_name:nil,conclusion:"success",started_at:nil,completed_at:nil)
    precondition(release.publication([job],digest:asset.digest!) && !release.publication([job],digest:"sha256:wrong"))
    #if os(macOS)
    try Release.verify(Data("abc".utf8),asset:asset)
    do { try Release.verify(Data("xyz".utf8),asset:asset); fatalError() } catch is Problem {}
    #endif
    print("PR signals and update checks passed")
}
try activityTests()
if let token = ProcessInfo.processInfo.environment["GITPULSE_CI_READ_TOKEN"] {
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
    let latest:Release = try await client.get(Release.path+"/latest")
    _ = try await latest.releaseBuild(client)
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
    precondition(TimingHistory.clock(start:start,duration:length,now:start.addingTimeInterval(10)) == "≈ 00:50 tilbage")
    precondition(TimingHistory.clock(start:start,duration:length,now:start.addingTimeInterval(65)) == "01:05 gået")
    print("Pulse groups and countdown OK")
}
try pulseTests()
