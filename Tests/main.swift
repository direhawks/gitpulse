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
