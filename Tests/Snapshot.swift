import SwiftUI
import AppKit

@MainActor func snapshot() throws {
    NSApp.applicationIconImage = NSImage(contentsOfFile:CommandLine.arguments[1])
    NSApp.appearance = NSAppearance(named:.darkAqua)
    let m = Model()
    m.account = "example"
    m.repo = "direhawks/meridian"
    m.repos = [m.repo,"direhawks/gitpulse"]
    m.overview = m.repos
    m.groups = [
        RunnerGroup(repo:m.repo,members:(1...5).map { Runner(id:$0,name:$0 == 3 ? "meridian-macbook-m4-arm64" : "meridian-ci-\($0)",status:"online",busy:$0 == 1 || $0 == 3) }),
        RunnerGroup(repo:"direhawks/renderbox",members:[Runner(id:1,name:"renderbox-4090",status:"offline",busy:false)]),
        RunnerGroup(repo:m.repos[1],members:[Runner(id:1,name:"MacBook",status:"offline",busy:false),Runner(id:2,name:"Mac mini",status:"online",busy:true)])
    ]
    let time = ISO8601DateFormatter()
    func sample(_ name:String,_ title:String,_ active:Bool) throws -> Pull {
        let start = time.string(from:Date().addingTimeInterval(-84))
        let extra = active ? #",{"name":"Mac-build","status":"IN_PROGRESS","startedAt":""# + start + #""},{"name":"Validering","status":"QUEUED"}"# : ""
        let json = """
        {"number":482,"title":"\(title)","url":"https://github.com/\(name)/pull/482","headRefOid":"abc","headRefName":"feature","baseRefName":"main","isDraft":false,"updatedAt":"2026-01-01T10:00:00Z","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"\(active ? "PENDING" : "SUCCESS")","contexts":{"totalCount":\(active ? 4 : 2),"nodes":[{"name":"Unit tests","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-01-01T10:00:00Z","completedAt":"2026-01-01T10:00:38Z"},{"name":"Regression tests","status":"\(active ? "IN_PROGRESS" : "COMPLETED")","startedAt":"\(start)","conclusion":\(active ? "null" : "\"SUCCESS\"")}\(extra)]}}}}]}}
        """
        return try GitHub.decode(Data(json.utf8))
    }
    let first = try sample(m.repo,"Opdatering af markedsdata",true)
    let second = try sample(m.repos[1],"Nye indstillinger",false)
    precondition(first.progress == "1/4" && second.progress == "2/2")
    m.pulls = [first,second]
    precondition(first.id != second.id && Command.merge(second).target(m.repo) == second.source)
    precondition(Command.failed(1,second.source).target(m.repo) == second.source)
    precondition(m.overviewRepos == m.repos)
    m.overview = []
    precondition(m.overviewRepos == [m.repo])
    m.overview = m.repos
    func render<V:View>(_ root:V,_ filename:String) throws {
    let view = NSHostingView(rootView:root)
    let size = view.fittingSize
    precondition(size == NSSize(width:490,height:545))
    let win = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    win.contentView = view
    win.orderFrontRegardless()
    view.layoutSubtreeIfNeeded()
    win.display()
    let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"out/"+filename+".png"))
    }
    let many = (1...12).map { Runner(id:$0,name:"langt-runnernavn-\($0)",status:"online",busy:false) }
    let board = RunnerBoard(groups:[RunnerGroup(repo:"team-a/meridian",members:many),
                                   RunnerGroup(repo:"team-b/meridian",members:many),m.groups[2]])
    precondition(board.title(0) == "team-a/meridian" && board.title(1) == "team-b/meridian")
    let grid = NSHostingView(rootView:board.frame(width:442))
    precondition(grid.fittingSize.width == 442 && grid.fittingSize.height > 120)
    m.groups.removeLast()
    m.repos.append("direhawks/renderbox")
    m.overview = m.repos
    let history:[Check] = try GitHub.decode(Data(#"[{"name":"Regression tests","conclusion":"SUCCESS","startedAt":"2026-01-01T10:00:00Z","completedAt":"2026-01-01T10:02:48Z"}]"#.utf8))
    m.timings[m.repo] = TimingHistory(history+history+history)
    try render(Panel(m:m,expandedID:first.id),"preview")
    precondition(Model.toggled(m.repo,in:m.repos) == Array(m.repos.dropFirst()))
    precondition(Model.toggled(m.repo,in:[m.repo]).isEmpty)
    m.repos.append("direhawks/ecopulse")
    m.overview = Array(m.repos.prefix(3))
    try render(Panel(m:m,showSettings:true),"settings")
    m.merged = [second]
    try render(Panel(m:m,initialTab:1),"pulls")
    m.runs = try GitHub.decode(Data(#"[{"id":10,"name":"GitPulse PR","html_url":"https://github.com/direhawks/gitpulse","status":"in_progress","head_branch":"build/gitpulse-1.10.2","display_title":"Runnerkort og smallere ikon","updated_at":"2026-01-01T10:00:00Z"},{"id":9,"name":"GitPulse udgivelse","html_url":"https://github.com/direhawks/gitpulse","status":"completed","conclusion":"success","head_branch":"main","display_title":"GitPulse 1.10.1","updated_at":"2026-01-01T10:00:00Z"}]"#.utf8))
    m.repo = m.repos[1]
    m.selectedRun = 10
    m.jobs = try GitHub.decode(Data(#"[{"id":1,"name":"Regression","html_url":"https://github.com","status":"completed","conclusion":"success"},{"id":2,"name":"macOS og ZIP-opdatering","html_url":"https://github.com","status":"in_progress","runner_name":"macos-15","started_at":"\#(time.string(from:Date().addingTimeInterval(-76)))","steps":[{"number":1,"name":"Build","status":"in_progress"}]},{"id":3,"name":"Testsignering","html_url":"https://github.com","status":"queued"}]"#.utf8))
    let groups = JobGroups(m.jobs)
    precondition(groups.visible.count == 1 && groups.queued.count == 1 && groups.completed.count == 1)
    try render(Panel(m:m,initialTab:2),"actions")
    print("Repository routing and preview OK")
}

