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
        RunnerGroup(repo:m.repo,members:(1...3).map { Runner(id:$0,name:"Linux 0\($0)",status:"online",busy:$0 == 1) }),
        RunnerGroup(repo:"direhawks/renderbox",members:[Runner(id:1,name:"renderbox-4090",status:"online",busy:false)]),
        RunnerGroup(repo:m.repos[1],members:[Runner(id:1,name:"MacBook",status:"offline",busy:false),Runner(id:2,name:"Mac mini",status:"online",busy:true)])
    ]
    let time = ISO8601DateFormatter()
    func sample(_ name:String,_ title:String,_ active:Bool) throws -> Pull {
        let start = time.string(from:Date().addingTimeInterval(-84))
        let json = """
        {"number":482,"title":"\(title)","url":"https://github.com/\(name)/pull/482","headRefOid":"abc","headRefName":"feature","baseRefName":"main","isDraft":false,"updatedAt":"2026-01-01T10:00:00Z","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"\(active ? "PENDING" : "SUCCESS")","contexts":{"totalCount":2,"nodes":[{"name":"Unit tests","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-01-01T10:00:00Z","completedAt":"2026-01-01T10:00:38Z"},{"name":"Regression tests","status":"IN_PROGRESS","startedAt":"\(start)"}]}}}}]}}
        """
        return try GitHub.decode(Data(json.utf8))
    }
    let first = try sample(m.repo,"Opdatering af markedsdata",true)
    let second = try sample(m.repos[1],"Nye indstillinger",false)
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
    let win = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    win.contentView = view
    win.orderFrontRegardless()
    view.layoutSubtreeIfNeeded()
    win.display()
    let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"out/"+filename+".png"))
    }
    let board = VStack(alignment:.leading,spacing:12) {
        ForEach(0..<3,id:\.self) { i in
            Text(["A   ·   Faste pladser","B   ·   Runnerfelter","C   ·   Én runner pr. linje"][i]).font(.headline)
            if i == 0 { RunnerBoard(groups:m.groups) } else { OptionBoard(groups:m.groups,variant:i) }
        }
    }.padding(16).frame(width:474).background(Color(red:0.135,green:0.14,blue:0.16)).environment(\.colorScheme,.dark)
    try render(board,"options")
    m.groups.remove(at:1)
    try render(Panel(m:m,expandedID:first.id),"preview")
    print("Repository routing and preview OK")
}

struct OptionBoard:View {
    let groups:[RunnerGroup]
    let variant:Int
    var body:some View {
        let board = RunnerBoard(groups:groups)
        VStack(alignment:.leading,spacing:variant == 1 ? 5 : 8) {
            ForEach(groups.indices,id:\.self) { i in
                let members = groups[i].members
                if variant == 1 {
                    HStack(spacing:6) {
                        board.tag(i).frame(width:98,alignment:.leading)
                        ForEach(members) { r in
                            board.runner(r).frame(width:members.count == 1 ? 289 : 83,alignment:.leading).padding(.horizontal,7).padding(.vertical,6)
                                .background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
                        }
                    }
                } else {
                    if i > 0 { Divider() }
                    ForEach(members) { r in
                        HStack(spacing:10) {
                            Group { if r.id == members.first?.id { board.tag(i) } else { Text("") } }.frame(width:105,alignment:.leading)
                            board.runner(r)
                            Spacer()
                            Text(!r.online ? "Offline" : (r.busy ? "Aktiv" : "Ledig")).font(.caption).foregroundStyle(!r.online ? Color.red : (r.busy ? Color.yellow : Color.secondary))
                        }
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(11).background(.white.opacity(0.035),in:RoundedRectangle(cornerRadius:10))
    }
}
