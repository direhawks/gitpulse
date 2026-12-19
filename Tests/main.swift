import Foundation

func selfTest() throws {
    let empty: Fleet = try GitHub.decode(Data(#"{"runners":[]}"#.utf8))
    precondition(empty.runners.isEmpty)
    let fleet: Fleet = try GitHub.decode(Data(#"{"runners":[{"id":7,"name":"Linux","status":"online","busy":true},{"id":9,"name":"Mac","status":"offline","busy":false}]}"#.utf8))
    precondition(fleet.runners.filter(\.online).count == 1)
    let jobs: Jobs = try GitHub.decode(Data(#"{"jobs":[{"id":3,"name":"Test","html_url":"https://github.com","status":"completed","started_at":"2026-01-01T10:00:00Z","completed_at":"2026-01-01T10:01:04Z"}]}"#.utf8))
    precondition(jobs.jobs[0].seconds == 64)
    let pull: Pull = try GitHub.decode(Data(#"{"number":4,"title":"Test","html_url":"https://github.com","head":{"sha":"abc"}}"#.utf8))
    precondition(pull.head.sha == "abc")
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
    let start = try GitHub.makeRequest("https://github.com/login/device/code",method:"POST",body:["client_id":"test","scope":"repo"])
    precondition(String(decoding:start.httpBody!,as:UTF8.self) == "client_id=test&scope=repo")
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
