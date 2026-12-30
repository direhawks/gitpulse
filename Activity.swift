import Foundation

// History filters are independent per tab and GitHub account.
struct HistoryFilter: Equatable {
    static let limits = [10,25,50]
    static let all = "*"
    // Empty means follow the repository in the main menu (legacy default).
    var scope = ""
    var limit = 10

    func repositories(current:String, selected:[String]) -> [String] {
        let names = selected.filter { !$0.isEmpty }
        if scope == Self.all { return names }
        if names.contains(scope) { return [scope] }
        return current.isEmpty ? [] : [current]
    }
    func normalized(selected:[String]) -> Self {
        var result = self
        if scope != Self.all && !selected.contains(scope) { result.scope = "" }
        if !Self.limits.contains(limit) { result.limit = 10 }
        return result
    }
    static func load(_ tab:String, account:String, defaults:UserDefaults = .standard) -> Self {
        let key = "history."+tab+"."+account
        let count = defaults.integer(forKey:key+".limit")
        return Self(scope:defaults.string(forKey:key+".scope") ?? "",
                    limit:limits.contains(count) ? count : 10)
    }
    func save(_ tab:String, account:String, defaults:UserDefaults = .standard) {
        let key = "history."+tab+"."+account
        defaults.set(scope,forKey:key+".scope")
        defaults.set(limit,forKey:key+".limit")
    }
}

struct HistoryCache<Item> {
    let repositories:[String]
    let limit:Int
    let items:[Item]
    let fetched:Date
    func usable(repositories:[String],limit:Int,maxAge:TimeInterval,now:Date = Date()) -> Bool {
        self.repositories == repositories && self.limit >= limit && now.timeIntervalSince(fetched) < maxAge
    }
}

struct JobStep: Decodable, Identifiable {
    let name,status:String
    let conclusion:String?
    let number:Int
    var id:Int { number }
}
struct Artifact:Decodable,Identifiable {
    let id:Int
    let name:String
    let expired:Bool
}
struct Artifacts:Decodable { let artifacts:[Artifact] }
struct Check:Decodable {
    let name,context,status,state,conclusion,detailsUrl,targetUrl:String?
    let startedAt,completedAt:Date?
    var running:Bool { status == "IN_PROGRESS" && completedAt == nil }
    var title:String { name ?? context ?? "Check" }
    var result:String { conclusion ?? status ?? state ?? "PENDING" }
    var link:String? { detailsUrl ?? targetUrl }
    var finished:Bool {
        status == "COMPLETED" || completedAt != nil || conclusion != nil ||
            ["SUCCESS","ERROR","FAILURE"].contains(state ?? "")
    }
    var passed:Bool { ["SUCCESS","NEUTRAL","SKIPPED"].contains(result) }
    var runID:Int? {
        guard let link, let u = URL(string:link), u.host == "github.com",
              let i = u.pathComponents.firstIndex(of:"runs"), i+1 < u.pathComponents.count else { return nil }
        return Int(u.pathComponents[i+1])
    }
}
enum Signal { case idle, waiting, failed, ready, merged }
struct Pull:Decodable,Identifiable {
    struct Commits:Decodable {
        struct Item:Decodable {
            struct Commit:Decodable {
                struct Rollup:Decodable {
                    struct Checks:Decodable { let nodes:[Check]; let totalCount:Int }
                    let state:String
                    let contexts:Checks
                }
                let statusCheckRollup:Rollup?
            }
            let commit:Commit
        }
        let nodes:[Item]
    }
    let number:Int
    let title,url,headRefOid,headRefName,baseRefName:String
    let isDraft:Bool
    let mergedAt:Date?
    let updatedAt:Date
    let mergeable,mergeStateStatus:String?
    let commits:Commits?
    var source:String { URL(string:url)?.pathComponents.dropFirst().prefix(2).joined(separator:"/") ?? "" }
    var id:String { source+"#"+String(number) }
    var rollup:Commits.Item.Commit.Rollup? { commits?.nodes.first?.commit.statusCheckRollup }
    var checks:[Check] { rollup?.contexts.nodes ?? [] }
    var progress:String? {
        guard let total = rollup?.contexts.totalCount, total > 0, mergedAt == nil else { return nil }
        // Never present a partial page as the complete result.
        if total != checks.count { return "\(total) checks" }
        return "\(checks.filter(\.finished).count)/\(total)"
    }
    var conflict:Bool { mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY" }
    var signal:Signal {
        if mergedAt != nil { return .merged }
        if conflict || ["ERROR","FAILURE"].contains(rollup?.state ?? "") { return .failed }
        if ["PENDING","EXPECTED"].contains(rollup?.state ?? "") { return .waiting }
        if !isDraft && mergeable == "MERGEABLE" && mergeStateStatus == "CLEAN" &&
            (rollup == nil || rollup?.state == "SUCCESS") { return .ready }
        return .idle
    }
    var summary:String {
        if mergedAt != nil { return "Merged" }
        if conflict { return "Conflicts" }
        if signal == .failed { return "Checks failed" }
        if isDraft { return "Draft" }
        if signal == .waiting { return checks.first(where: { $0.status == "IN_PROGRESS" }).map { $0.title+" running" } ?? "Waiting for checks" }
        if signal == .ready { return rollup == nil ? "Ready to merge" : "All checks passed" }
        if mergeStateStatus == "BEHIND" { return "Branch needs updating" }
        return "Awaiting review"
    }
    static func menu(_ open:[Pull]) -> Signal {
        for s in [Signal.failed,.waiting,.ready] where open.contains(where: { $0.signal == s }) { return s }
        return .idle
    }
}
struct PullResponse:Decodable {
    struct Payload:Decodable {
        struct Project:Decodable {
            struct Page:Decodable {
                struct Cursor:Decodable { let endCursor:String?; let hasNextPage:Bool }
                let nodes:[Pull]
                let pageInfo:Cursor
            }
            let pullRequests:Page
        }
        let repository:Project?
    }
    struct Issue:Decodable { let message:String }
    let data:[String:Payload.Project?]?
    let errors:[Issue]?
}
extension GitHub {
    func pullList(_ repo:String, merged:Bool) async throws -> [Pull] {
        try await pullBatch([repo],merged:merged)
    }
    func pullBatch(_ repos:[String], merged:Bool = false, limit:Int = 10) async throws -> [Pull] {
        try await Self.pullHistory(repos,merged:merged,limit:limit) { query in
            try Self.decode(await Self.request("https://api.github.com/graphql",token:token,method:"POST",body:["query":query]))
        }
    }
    static func pullHistory(_ repos:[String],merged:Bool,limit:Int,fetch:(String) async throws -> PullResponse) async throws -> [Pull] {
        let count = HistoryFilter.limits.contains(limit) ? limit : 10
        var result:[Pull] = []
        var pending = repos.map { ($0,"") }
        var seen = Set<String>()
        while !pending.isEmpty {
            let group = Array(pending.prefix(8))
            pending.removeFirst(group.count)
            var fields = [String]()
            for (i,pair) in group.enumerated() {
                let (repo,cursor) = pair
                let alias = "r"+String(i)
                let parts = repo.split(separator:"/")
                guard parts.count == 2, repo.range(of:"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$",options:.regularExpression) != nil else { throw Problem("Invalid repository.") }
                fields.append("""
              \(alias): repository(owner:"\(parts[0])",name:"\(parts[1])") {
                pullRequests(first:20,states:[\(merged ? "MERGED" : "OPEN")],orderBy:{field:UPDATED_AT,direction:DESC} \(cursor)) {
                  pageInfo { endCursor hasNextPage }
                  nodes {
                    number title url headRefOid headRefName baseRefName isDraft mergedAt updatedAt mergeable mergeStateStatus
                    commits(last:1) { nodes { commit { statusCheckRollup {
                      state contexts(first:50) {
                        totalCount nodes {
                          ... on CheckRun { name status conclusion startedAt completedAt detailsUrl }
                          ... on StatusContext { context state targetUrl }
                        }
                      }
                    } } } }
                  }
                }
              }
            """)
            }
            let query = "query {"+fields.joined(separator:" ")+"}"
            let reply = try await fetch(query)
            for (i,pair) in group.enumerated() {
                guard let project = reply.data?["r"+String(i)] ?? nil,
                      project.pullRequests.nodes.allSatisfy({ $0.source.lowercased() == pair.0.lowercased() }) else {
                    throw Problem("Could not fetch pull requests from "+pair.0+". "+(reply.errors?.first?.message ?? ""))
                }
                let page = project.pullRequests
                result += page.nodes.filter { seen.insert($0.id).inserted }
                if merged {
                    result = Self.mergedHistory(result,limit:count)
                    if result.count >= count, let boundary = page.nodes.last?.updatedAt,
                       let cutoff = result[count-1].mergedAt, boundary < cutoff { continue }
                }
                if page.pageInfo.hasNextPage, let next = page.pageInfo.endCursor {
                    let literal = String(decoding:try JSONEncoder().encode(next),as:UTF8.self)
                    pending.append((pair.0,",after:"+literal))
                }
            }
        }
        return merged ? Self.mergedHistory(result,limit:count) : result.sorted { $0.updatedAt > $1.updatedAt }
    }
    static func mergedHistory(_ pulls:[Pull],limit:Int) -> [Pull] {
        var seen = Set<String>()
        return Array(pulls.filter { $0.mergedAt != nil && seen.insert($0.id).inserted }.sorted {
            if $0.mergedAt != $1.mergedAt { return $0.mergedAt! > $1.mergedAt! }
            return $0.id < $1.id
        }.prefix(limit))
    }
    func jobList(_ path:String) async throws -> [Job] {
        var list:[Job] = []
        var page = 1
        while true {
            let batch:Jobs = try await get(path+"/jobs?per_page=100&page=\(page)")
            list += batch.jobs
            if batch.jobs.count < 100 { return list }
            page += 1
        }
    }
}

extension Check {
    static func elapsed(start:Date?,end:Date?,active:Bool,now:Date) -> String {
        guard let start, let stop = end ?? (active ? now : nil) else { return "–" }
        let t = max(0,Int(stop.timeIntervalSince(start)))
        return t < 3600 ? String(format:"%02d:%02d",t/60,t%60) : String(format:"%d:%02d:%02d",t/3600,t/60%60,t%60)
    }
}

struct RunnerGroup:Identifiable {
    let repo:String
    let members:[Runner]
    var id:String { repo }
    var name:String { String(repo.split(separator:"/").last ?? "") }
}
extension GitHub {
    static func latestRuns(limit:Int = 10,fetch:(Int) async throws -> Runs) async throws -> [Run] {
        var kept:[Run] = []
        var seen = Set<Int>()
        var page = 1
        while kept.count < limit {
            let batch = try await fetch(page).workflow_runs
            for run in batch where run.conclusion != "skipped" && seen.insert(run.id).inserted {
                kept.append(run)
                if kept.count == limit { return kept }
            }
            if batch.count < 100 { break }
            page += 1
        }
        return kept
    }
    static func runHistory(_ runs:[Run],limit:Int) -> [Run] {
        var seen = Set<Int>()
        return Array(runs.filter { $0.conclusion != "skipped" && seen.insert($0.id).inserted }.sorted {
            let a = $0.created_at ?? $0.updated_at, b = $1.created_at ?? $1.updated_at
            return a == b ? $0.id > $1.id : a > b
        }.prefix(limit))
    }
    func recentRuns(_ repo:String,limit:Int) async throws -> [Run] {
        let runs = try await Self.latestRuns(limit:limit) { page in
            try await get("/repos/\(repo)/actions/runs?per_page=100&page=\(page)")
        }
        guard runs.allSatisfy({ $0.source.lowercased() == repo.lowercased() }) else {
            throw Problem("Could not verify runs from "+repo+".")
        }
        return runs
    }
    func groups(_ repos:[String]) async throws -> ([RunnerGroup],String) {
        var groups:[RunnerGroup] = []
        var issues:[String] = []
        for repo in repos {
            var members:[Runner] = []
            do {
                var page = 1
                while true {
                    let result:Fleet = try await get("/repos/\(repo)/actions/runners?per_page=100&page=\(page)")
                    members += result.runners
                    if result.runners.count < 100 { break }
                    page += 1
                }
                if !members.isEmpty { groups.append(RunnerGroup(repo:repo,members:members.sorted { $0.name < $1.name })) }
            } catch let failure as Reconnect { throw failure }
            catch {
                try Task.checkCancellation()
                issues.append(repo+" · "+error.localizedDescription)
            }
        }
        return (groups,issues.joined(separator:"\n"))
    }
}

struct CheckGroups {
    let running, queued, completed, failed:[Check]
    init(_ checks:[Check]) {
        running = checks.filter { !$0.finished && $0.running }
        queued = checks.filter { !$0.finished && !$0.running }
        completed = checks.filter { $0.finished && $0.passed }
        failed = checks.filter { $0.finished && !$0.passed }
    }
}

struct TimingHistory {
    let medians:[String:TimeInterval]
    init(_ checks:[Check]) {
        let durations = Dictionary(grouping:checks,by: \.title)
        medians = durations.compactMapValues { group -> TimeInterval? in
            let times = group.compactMap { check -> TimeInterval? in
                guard check.result == "SUCCESS", let start = check.startedAt,
                      let end = check.completedAt, end > start else { return nil }
                return end.timeIntervalSince(start)
            }.sorted()
            guard times.count >= 3 else { return nil }
            return (times[(times.count-1)/2] + times[times.count/2])/2
        }
    }
    static func clock(start:Date?, duration:TimeInterval?, now:Date) -> String {
        guard let start else { return "Running" }
        if let duration {
            let finish = start.addingTimeInterval(duration)
            if finish > now {
                return "≈ "+Check.elapsed(start:now,end:finish,active:false,now:now)+" remaining"
            }
        }
        return Check.elapsed(start:start,end:nil,active:true,now:now)+" elapsed"
    }
}

struct JobGroups {
    var visible = [Job]()
    var completed = [Job]()
    var queued = [Job]()
    init(_ jobs:[Job]) {
        for job in jobs {
            switch job.status {
            case "in_progress": visible.append(job)
            case "completed":
                if ["success","skipped","neutral"].contains(job.conclusion ?? "") { completed.append(job) }
                else { visible.append(job) }
            default: queued.append(job)
            }
        }
    }
}
