import Foundation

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
    var title:String { name ?? context ?? "Check" }
    var result:String { conclusion ?? status ?? state ?? "PENDING" }
    var link:String? { detailsUrl ?? targetUrl }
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
    var id:Int { number }
    var rollup:Commits.Item.Commit.Rollup? { commits?.nodes.first?.commit.statusCheckRollup }
    var checks:[Check] { rollup?.contexts.nodes ?? [] }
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
        if conflict { return "Konflikter" }
        if signal == .failed { return "Checks fejlet" }
        if isDraft { return "Kladde" }
        if signal == .waiting { return checks.first(where: { $0.status == "IN_PROGRESS" }).map { $0.title+" kører" } ?? "Afventer checks" }
        if signal == .ready { return rollup == nil ? "Klar til merge" : "Alle checks godkendt" }
        if mergeStateStatus == "BEHIND" { return "Grenen skal opdateres" }
        return "Afventer godkendelse"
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
    let data:Payload?
    let errors:[Issue]?
}
extension GitHub {
    func pullList(_ repo:String, merged:Bool) async throws -> [Pull] {
        let parts = repo.split(separator:"/")
        guard parts.count == 2, repo.range(of:"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$",options:.regularExpression) != nil else { throw Problem("Ugyldigt repository.") }
        var result:[Pull] = []
        var cursor = ""
        repeat {
            let query = """
            query {
              repository(owner:"\(parts[0])",name:"\(parts[1])") {
                pullRequests(first:20,states:[\(merged ? "MERGED" : "OPEN")],orderBy:{field:UPDATED_AT,direction:DESC} \(cursor)) {
                  pageInfo { endCursor hasNextPage }
                  nodes {
                    number title url headRefOid headRefName baseRefName isDraft mergedAt updatedAt mergeable mergeStateStatus
                    commits(last:1) { nodes { commit { statusCheckRollup {
                      state contexts(first:50) {
                        totalCount nodes {
                          ... on CheckRun { name status conclusion detailsUrl }
                          ... on StatusContext { context state targetUrl }
                        }
                      }
                    } } } }
                  }
                }
              }
            }
            """
            let data = try await Self.request("https://api.github.com/graphql",token:token,method:"POST",body:["query":query])
            let reply:PullResponse = try Self.decode(data)
            guard let page = reply.data?.repository?.pullRequests else {
                throw Problem(reply.errors?.first?.message ?? "Kunne ikke hente pull requests.")
            }
            result += page.nodes
            if merged {
                result.sort { ($0.mergedAt ?? .distantPast) > ($1.mergedAt ?? .distantPast) }
                if result.count >= 10, let boundary = page.nodes.last?.updatedAt,
                   let tenth = result[9].mergedAt, boundary <= tenth { break }
            }
            guard page.pageInfo.hasNextPage, let next = page.pageInfo.endCursor else { break }
            let literal = String(decoding:try JSONEncoder().encode(next),as:UTF8.self)
            cursor = ",after:"+literal
        } while true
        return merged ? Array(result.prefix(10)) : result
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
