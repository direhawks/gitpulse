import SwiftUI
import AppKit

struct Panel: View {
    @ObservedObject var m: Model
    @State private var tab = 0
    @State private var settings = false
    @State private var preferenceTab = 0
    let tabs = ["Oversigt","Pulls","Actions"]
    @State private var selectedPull:String?
    @State private var selectedJob:Int?
    @State private var askUpdate = false
    private let mint = Color(red:0.39,green:0.84,blue:0.65)
    private let dark = Color(red:0.09,green:0.095,blue:0.11)
    init(m:Model, expandedID:String? = nil, showSettings:Bool = false, initialTab:Int = 0) {
        self.m = m
        _tab = State(initialValue:initialTab)
        _settings = State(initialValue:showSettings)
        _selectedPull = State(initialValue:expandedID)
    }
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:40,height:40)
                Text("GitPulse").font(.custom("Poppins-Bold",fixedSize:20))
                Spacer()
                if settings { Text("Indstillinger").foregroundStyle(.secondary) }
                else if !m.repos.isEmpty {
                    Menu {
                        ForEach(m.repos,id:\.self) { name in Button(name) { m.select(name) } }
                    } label: {
                        Text(m.repo.split(separator:"/").last.map(String.init) ?? "Repo").lineLimit(1)
                    }.frame(width:145).controlSize(.large).disabled(m.sending).help(m.repo)
                }
                if !m.account.isEmpty {
                    Button { settings.toggle() } label: { Image(systemName:settings ? "xmark.circle" : "gearshape") }
                        .buttonStyle(.plain).help("Indstillinger")
                }
            }
            if m.savePending && !m.needsLogin {
                HStack {
                    Text("Login er aktivt, men kunne ikke gemmes i Nøglering.").font(.callout)
                    Button("Gem igen") { m.saveLogin() }
                }
            }
            if !m.error.isEmpty {
                HStack {
                    Text(m.error).foregroundStyle(.red).textSelection(.enabled)
                    if m.retryVault {
                        Button("Prøv igen") { m.restore() }
                    }
                    if m.needsLogin {
                        Button("Forbind igen") { settings = false; tab = 0; m.reconnect() }
                            .disabled(m.sending || m.busy)
                    }
                }
            }
            if m.account.isEmpty { ScrollView { VStack(spacing:12) { login }.padding(.trailing,12) } }
            else if settings { preferences }
            else { dashboard }
            Divider()
            HStack {
                if m.busy || m.sending { ProgressView().controlSize(.small) }
                if let date = m.updated { Text("Opdateret "+date.formatted(date:.omitted,time:.standard)) }
                else { Text("GitPulse "+m.version) }
                Spacer()
                if let release = m.release {
                    Button("Opdater "+release.version) { askUpdate = true }
                        .buttonStyle(.borderedProminent).tint(.red).foregroundStyle(.white).disabled(m.sending || m.savePending)
                        .alert("Opdater og genstart GitPulse?",isPresented:$askUpdate) {
                            Button("Annuller",role:.cancel) {}
                            Button("Opdater") { settings = false; m.install() }
                        } message: { Text("Version "+release.version+" hentes fra direhawks/gitpulse og bygges på din Mac med Apples Command Line Tools.") }
                }
                if !m.account.isEmpty {
                    Button { m.refresh(reload:true) } label: { Image(systemName:"arrow.clockwise") }
                        .help("Opdater alle data").disabled(m.busy || m.sending)
                }
                Button("Afslut") { NSApp.terminate(nil) }.disabled(m.sending)
            }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
        }
        .padding(16).frame(width:490,height:545,alignment:.top)
        .background(settings ? Color(red:0.135,green:0.14,blue:0.16) : Color(red:0.087,green:0.098,blue:0.137))
        .preferredColorScheme(.dark).environment(\.colorScheme,.dark).tint(.mint)
        .onChange(of:m.repo) { _ in selectedPull = nil; selectedJob = nil }
        .onChange(of:m.pullFilter) { _ in selectedPull = nil }
        .onChange(of:m.selectedRun) { _ in selectedJob = nil }
        .onChange(of:tab) { _ in selectedPull = nil; selectedJob = nil; m.selectRun(nil); m.changeTab(tab) }
    }
    @ViewBuilder var login: some View {
        Divider()
        if m.loggingIn {
            if m.code.isEmpty { ProgressView("Kontakter GitHub…") }
            else {
                Text("Indtast koden på github.com/login/device")
                Text(m.code).font(.system(size:28,weight:.semibold,design:.monospaced)).foregroundStyle(.mint).textSelection(.enabled)
                HStack {
                    Button("Kopiér kode") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(m.code,forType:.string)
                    }
                    Button("Åbn GitHub") { m.openDevice() }
                }
                Text("Venter på din godkendelse…").foregroundStyle(.secondary)
            }
            Button("Annuller") { m.cancel() }
        } else {
            Text("Forbind din GitHub-konto").font(.headline)
            Text("Indsæt det offentlige Client ID fra din OAuth-app. Aktivér Enable Device Flow. Brug aldrig en Client Secret eller et token.")
                .fixedSize(horizontal:false,vertical:true)
            TextField("Client ID",text:$m.client).textFieldStyle(.roundedBorder)
            Text("GitPulse beder om repo-adgang, som giver læse- og skriveadgang til dine tilgængelige repos, også private. GitPulse beder også om automatisk fornyelse og gemmer login i Nøglering.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Button("Log ind med GitHub") { m.login() }.buttonStyle(.borderedProminent).disabled(!m.valid)
            Link("Registrer en OAuth-app på GitHub",destination:URL(string:"https://github.com/settings/applications/new")!)
        }
    }
    var scopeMenu:some View {
        Menu {
            Button("Følg valgt repo") { m.choose([]) }
            Divider()
            ForEach(m.repos,id:\.self) { name in
                Toggle(name,isOn:Binding(get:{ m.overviewRepos.contains(name) },set:{ yes in
                    if yes != m.overviewRepos.contains(name) { m.choose(Model.toggled(name,in:m.overviewRepos)) }
                }))
            }
        } label: {
            Label(m.overview.isEmpty ? "Valgt repo" : String(m.overview.count)+" repos",systemImage:"square.stack").font(.caption)
        }.menuStyle(.borderlessButton).disabled(m.sending).help(m.overviewRepos.joined(separator:", "))
    }
    func segments(_ names:[String], selection:Binding<Int>, accent:Bool = false) -> some View {
        HStack(spacing:2) {
            ForEach(names.indices,id:\.self) { i in
                let active = selection.wrappedValue == i
                Button { selection.wrappedValue = i } label: {
                    Text(names[i]).font(.system(size:12,weight:.medium))
                        .frame(maxWidth:.infinity).padding(.vertical,6)
                        .contentShape(Rectangle())
                        .foregroundStyle(active ? (accent ? mint : Color.white) : .white.opacity(0.65))
                        .background(active ? (accent ? mint : Color.white).opacity(0.19) : .clear,in:RoundedRectangle(cornerRadius:7))
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(3).background(dark,in:RoundedRectangle(cornerRadius:9))
    }
    func card<C:View>(spacing:CGFloat = 10,@ViewBuilder content:()->C) -> some View {
        VStack(alignment:.leading,spacing:spacing,content:content)
            .frame(maxWidth:.infinity,alignment:.leading).padding(13)
            .background(.white.opacity(0.038),in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).stroke(.white.opacity(0.07)))
    }
    var overviewPreferences:some View {
        let intervals = Model.intervals
        return VStack(alignment:.leading,spacing:9) {
            card(spacing:7) {
                HStack {
                    Text("Opdateringsinterval").bold()
                    Spacer()
                    Text("\(m.interval) sek.").bold().foregroundStyle(mint)
                }
                segments(intervals.map { "\($0) s" },selection:Binding(
                    get:{ intervals.firstIndex(of:m.interval) ?? 2 },
                    set:{ m.interval = intervals[$0] }),accent:true)
            }
            card(spacing:7) {
                HStack {
                    Text("Repos i Oversigt").bold()
                    Spacer()
                    Text("\(m.overviewRepos.count) valgte").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Følg valgt repo")
                    Spacer()
                    Toggle("Følg valgt repo",isOn:Binding(get:{ m.overview.isEmpty },
                    set:{ m.choose($0 ? [] : [m.repo]) })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                ForEach(m.repos,id:\.self) { name in
                    Divider()
                    let selected = m.overviewRepos.contains(name)
                    Button {
                        m.choose(Model.toggled(name,in:m.overviewRepos))
                    } label: {
                        HStack(spacing:9) {
                            Circle().fill(m.repoColor(name)).frame(width:9,height:9)
                            Text(m.repoLabel(name)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Image(systemName:selected ? "checkmark.square.fill" : "square")
                                .font(.system(size:16)).foregroundStyle(selected ? mint : Color.secondary)
                        }.frame(minHeight:18).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(name).accessibilityValue(selected ? "Valgt" : "Ikke valgt")
                }
            }.disabled(m.sending || m.repo.isEmpty)
            Text("Pulls og Actions kan vise ét repo eller alle repos valgt i Oversigt.").font(.caption).foregroundStyle(.secondary)
            if m.interval == 1 { Text("Ved tæt trafik tilpasses intervallet til GitHubs kapacitet.").font(.caption).foregroundStyle(.secondary) }
        }
    }
    var preferences:some View {
        VStack(spacing:12) {
            segments(["Oversigt","Konto","Opdateringer"],selection:$preferenceTab)
            ScrollView {
                VStack(spacing:12) {
                    if preferenceTab == 0 { overviewPreferences }
                    else if preferenceTab == 1 {
                        card {
                            HStack {
                                Text(String(m.account.prefix(1)).uppercased()).bold().foregroundStyle(mint)
                                    .frame(width:34,height:34).background(mint.opacity(0.13),in:Circle())
                                VStack(alignment:.leading) {
                                    Text(m.account).bold()
                                    Text(m.loginStatus).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Link("Administrer adgang",destination:URL(string:"https://github.com/settings/applications")!)
                            }
                            Divider()
                            Toggle("Skrivebeskyttelse",isOn:$m.readOnly).toggleStyle(.switch).controlSize(.small)
                            Text("Deaktiverer merge og genkørsel i GitPulse.").font(.caption).foregroundStyle(.secondary)
                            if !m.runnerError.isEmpty { Text(m.runnerError).font(.caption) }
                            Divider()
                            Button("Log ud") { m.logout(); settings = false; tab = 0 }.foregroundStyle(.red).disabled(m.sending)
                        }
                    } else {
                        card {
                            Label("GitPulse "+m.version,systemImage:"arrow.down.circle").font(.headline).foregroundStyle(mint)
                            if !m.updateMessage.isEmpty { Text(m.updateMessage).foregroundStyle(.secondary) }
                            Button("Søg efter opdateringer") { m.checkUpdate(force:true) }
                        }
                    }
                }.padding(.trailing,14)
            }.id(preferenceTab)
        }.frame(maxHeight:.infinity)
    }
    func label(_ s:String) -> String {
        ["success":"Gennemført","failure":"Fejlet","in_progress":"Kører","queued":"I kø","cancelled":"Annulleret","skipped":"Sprunget over","waiting":"Venter","timed_out":"Tidsgrænse nået"][s.lowercased()] ?? s
    }
    func color(_ s:String) -> Color {
        switch s.lowercased() {
        case "success": return .mint
        case "failure","timed_out","action_required": return .red
        case "in_progress","queued","waiting": return .yellow
        default: return .secondary
        }
    }
    func symbol(_ s:String) -> String {
        switch s.lowercased() {
        case "success": return "checkmark.circle"
        case "failure","timed_out","action_required": return "xmark.circle"
        default: return "clock"
        }
    }
}

extension Panel {
    var dashboard:some View {
        VStack(spacing:10) {
            HStack(spacing:18) {
                ForEach(tabs.indices,id:\.self) { i in
                    Button { tab = i } label: {
                        Text(tabs[i]).fontWeight(i == tab ? .semibold : .regular)
                            .foregroundStyle(i == tab ? mint : Color.secondary)
                            .padding(.horizontal,3).padding(.bottom,9).padding(.top,3)
                            .overlay(alignment:.bottom) { if i == tab { Rectangle().fill(mint).frame(height:2) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                if tab == 0 { scopeMenu.fixedSize().padding(.bottom,6) }
            }.background(alignment:.bottom) { Divider() }
            if !m.note.isEmpty {
                HStack { Text(m.note).font(.callout); Spacer(); Button("OK") { m.note = "" } }
            }
            if let action = m.command {
                VStack {
                    Text(action.label+" i "+action.target+"?").lineLimit(3)
                    HStack {
                        Button("Annuller") { m.command = nil }
                        Button("Bekræft") { m.perform() }.disabled(m.sending || m.readOnly)
                    }
                }.padding(9).background(dark,in:RoundedRectangle(cornerRadius:9))
            }
            if tab != 0 { historyBar }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if tab == 0 { fleet }
                    if tab == 2 { actions }
                    else { pullList }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,16)
            }.frame(maxHeight:.infinity).id(String(tab)+m.repo)
        }
    }
    var historyBar:some View {
        let filter = m.historyFilter(tab)
        let limits = HistoryFilter.limits
        return HStack(spacing:8) {
            Menu {
                Button { m.setHistory(tab,scope:HistoryFilter.all) } label: {
                    if filter.scope == HistoryFilter.all { Label("Alle valgte repos",systemImage:"checkmark") }
                    else { Text("Alle valgte repos") }
                }
                Button { m.setHistory(tab,scope:"") } label: {
                    if filter.scope.isEmpty { Label("Følg repo øverst",systemImage:"checkmark") }
                    else { Text("Følg repo øverst") }
                }
                Divider()
                ForEach(m.overviewRepos,id:\.self) { source in
                    Button { m.setHistory(tab,scope:source) } label: {
                        if filter.scope == source { Label(m.repoLabel(source),systemImage:"checkmark") }
                        else { Text(m.repoLabel(source)) }
                    }
                }
            } label: {
                Label(filter.scope == HistoryFilter.all ? "Alle valgte repos" :
                      m.repoLabel(filter.scope.isEmpty ? m.repo : filter.scope),systemImage:"square.stack")
                .lineLimit(1).truncationMode(.middle)
            }.frame(maxWidth:.infinity).help(m.historyRepos(tab).joined(separator:", "))
            segments(limits.map(String.init),selection:Binding(
                get:{ limits.firstIndex(of:m.historyFilter(tab).limit) ?? 0 },
                set:{ m.setHistory(tab,limit:limits[$0]) }),accent:true)
                .frame(width:128).accessibilityLabel("Antal seneste resultater")
        }.disabled(m.sending || m.repo.isEmpty)
    }
    func heading(_ title:String,_ detail:String) -> some View {
        HStack { Text(title); Spacer(); Text(detail) }
            .font(.system(size:10,weight:.semibold)).tracking(1.3).textCase(.uppercase)
            .foregroundStyle(.secondary).padding(.top,5)
    }
    @ViewBuilder var fleet:some View {
        if !m.groups.isEmpty { RunnerBoard(groups:m.groups) }
    }
    @ViewBuilder var pullList:some View {
        let list = tab == 0 ? m.pulls : m.merged
        if tab != 0 { heading("Senest merged","\(list.count) af \(m.pullFilter.limit)") }
        if list.isEmpty {
            Text(m.busy && (tab != 0 || m.updated == nil) ? "Henter…" : (tab == 0 ? "Ingen åbne pull requests" : "Ingen flettede pull requests")).foregroundStyle(.secondary)
        }
        ForEach(list) { p in
            let tint:Color = p.signal == .merged ? .purple : (p.signal == .failed ? .red : (p.signal == .ready ? mint : .yellow))
            PulseCard(tint:tint) {
                pullRow(p,tint:tint)
                if selectedPull == p.id {
                    pullDetails(p).id(p.id+p.headRefOid)
                        .task(id:p.id+p.headRefOid+String(p.checks.contains { $0.running })) { await m.loadTimings(for:p) }
                }
            }
        }
    }
    func pullRow(_ p:Pull,tint:Color) -> some View {
        let active = p.checks.filter(\.running).count
        let summary = p.signal == .waiting && active > 0 ? "\(active) kører" : p.summary
        return HStack(spacing:10) {
            Button { selectedPull = selectedPull == p.id ? nil : p.id } label: {
                HStack(spacing:11) {
                    PulseRing(tint:tint,symbol:p.mergedAt == nil ? "arrow.triangle.branch" : "arrow.triangle.merge",
                              total:p.mergedAt == nil ? (p.rollup?.contexts.totalCount ?? 0) : 0,
                              complete:p.checks.filter(\.finished).count,partial:p.rollup?.contexts.totalCount != p.checks.count)
                        .help(p.progress ?? p.summary)
                    VStack(alignment:.leading,spacing:4) {
                        Text(p.title).fontWeight(.semibold).lineLimit(2)
                        HStack(spacing:4) {
                            if tab == 0 || !m.pullFilter.scope.isEmpty {
                                Text(m.repoLabel(p.source)).foregroundStyle(m.repoColor(p.source)).fontWeight(.semibold)
                                    .truncationMode(.middle).help(p.source)
                            }
                            Text("#\(p.number)").fixedSize()
                            Text("· "+(p.mergedAt?.formatted() ?? summary)).layoutPriority(-1)
                        }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if p.signal == .ready && !m.readOnly {
                Button("Merge") { m.command = .merge(p) }.buttonStyle(.borderedProminent)
                    .tint(Color(red:0.13,green:0.49,blue:0.33)).disabled(m.sending)
            } else {
                Text(p.signal == .merged ? "Merged" : (p.signal == .failed ? "Fejl" : (p.signal == .ready ? "Klar" : "Afventer")))
                    .font(.caption.bold()).foregroundStyle(tint).padding(7).background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:7))
            }
        }
    }
    @ViewBuilder func checkRows(_ checks:[Check],_ p:Pull) -> some View {
        ForEach(checks.indices,id:\.self) { i in
            let c = checks[i]
            HStack(spacing:7) {
                Image(systemName:c.running ? "timer" : c.finished ? (c.passed ? "checkmark" : "xmark.circle") : "clock")
                    .foregroundStyle(c.running ? Color.yellow : c.finished ? (c.passed ? mint : Color.red) : Color.secondary)
                Text(c.title).lineLimit(1).truncationMode(.middle).help(c.title)
                Spacer(minLength:0)
                if c.running {
                    ActiveTime(start:c.startedAt,duration:m.timings[p.source]?.medians[c.title])
                } else if c.finished {
                    if let id = c.runID, c.result == "FAILURE" { control("Genkør",.failed(id,p.source)) }
                    if c.result != "SUCCESS" { Text(label(c.result)).font(.caption).foregroundStyle(.secondary) }
                    if c.completedAt != nil { ClockBadge(start:c.startedAt,end:c.completedAt,active:false) }
                }
            }.font(.callout)
        }
    }
    func pullDetails(_ p:Pull) -> some View {
        let groups = CheckGroups(p.checks)
        let total = p.rollup?.contexts.totalCount ?? 0
        return VStack(alignment:.leading,spacing:9) {
            if total > 0 && total == p.checks.count {
                HStack(spacing:total > 24 ? 1 : 3) {
                    ForEach(p.checks.indices,id:\.self) { i in
                        let c = p.checks[i]
                        Capsule().fill(c.finished ? (c.passed ? mint : Color.red) : (c.running ? Color.yellow : Color.white.opacity(0.12)))
                            .frame(height:4).help(c.title)
                    }
                }
            }
            if total > p.checks.count { Text("Viser \(p.checks.count) af \(total) checks").font(.caption) }
            if !groups.failed.isEmpty { checkRows(groups.failed,p) }
            if !groups.running.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text("KØRER NU").font(.caption.bold()).tracking(1).foregroundStyle(.secondary)
                    checkRows(groups.running,p)
                }.padding(10).background(dark.opacity(0.75),in:RoundedRectangle(cornerRadius:9))
            }
            CheckDisclosure(groups:groups) { checks in checkRows(checks,p) }
            HStack {
                Text(p.conflict ? "Konflikter" : p.headRefName+" → "+p.baseRefName).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(p.conflict ? Color.red : Color.secondary).help(p.headRefName+" → "+p.baseRefName)
                Spacer()
                external("Vis kode",p.url+"/files")
                external("Åbn på GitHub",p.url)
            }.font(.caption)
        }
    }
    @ViewBuilder func control(_ title:String,_ action:Command) -> some View {
        if !m.readOnly { Button(title) { m.command = action }.disabled(m.sending).controlSize(.small) }
    }
    @ViewBuilder func external(_ label:String,_ link:String) -> some View {
        if let url = URL(string:link), url.scheme == "https", url.host == "github.com" {
            Link(label,destination:url).font(.caption).foregroundStyle(mint)
        }
    }
    @ViewBuilder var actions:some View {
        heading("Seneste Actions","\(m.runs.count) af \(m.actionFilter.limit)")
        if !m.runIssue.isEmpty { Text(m.runIssue).foregroundStyle(.orange) }
        else if m.runs.isEmpty { Text(m.busy ? "Henter…" : "Ingen kørsler").foregroundStyle(.secondary) }
        ForEach(m.runs) { run in
            let state = run.conclusion ?? run.status
            let tint = color(state)
            let open = m.selectedRun == run.id
            PulseCard(tint:tint) {
                Button {
                    selectedJob = nil
                    m.selectRun(open ? nil : run.id)
                } label: {
                    HStack(spacing:11) {
                        PulseRing(tint:tint,symbol:symbol(state),total:open ? m.jobs.count : 0,
                                  complete:open ? m.jobs.filter { $0.status == "completed" }.count : 0)
                        VStack(alignment:.leading,spacing:4) {
                            Text(run.name ?? "Workflow").fontWeight(.semibold).lineLimit(2)
                            if !m.actionFilter.scope.isEmpty {
                                Text(m.repoLabel(run.source)).font(.caption.weight(.semibold))
                                    .foregroundStyle(m.repoColor(run.source)).lineLimit(1).truncationMode(.middle).help(run.source)
                            }
                            Text([run.head_branch,run.display_title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:" · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength:0)
                        Text(label(state)).font(.caption.bold()).foregroundStyle(tint).padding(7)
                            .background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:7)).fixedSize()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if open { runDetails(run).id(run.id) }
            }
        }
    }
    func runDetails(_ r:Run) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text((r.created_at ?? r.updated_at).formatted()+" · "+(r.event ?? "Workflow")).font(.caption).foregroundStyle(.secondary)
            HStack {
                if r.active { control("Annuller kørsel",.cancel(r.id,r.source)) }
                else {
                    if r.failed { control("Genkør fejlede",.failed(r.id,r.source)) }
                    control("Genkør alle",.all(r.id,r.source))
                }
                if let workflow = r.workflow_id, let ref = r.head_branch { control("Start ny",.dispatch(workflow,ref,r.source)) }
            }
            if m.detailBusy && m.jobs.isEmpty { ProgressView().controlSize(.small) }
            if !m.detailIssue.isEmpty { Text(m.detailIssue).foregroundStyle(.orange) }
            let groups = JobGroups(m.jobs)
            ForEach(groups.visible) { job in jobRow(job,source:r.source) }
            if !groups.completed.isEmpty {
                DisclosureGroup("\(groups.completed.count) afsluttet") {
                    ForEach(groups.completed) { job in jobRow(job,source:r.source) }
                }
            }
            if !groups.queued.isEmpty {
                DisclosureGroup("\(groups.queued.count) i kø") {
                    ForEach(groups.queued) { job in jobRow(job,source:r.source) }
                }
            }
            ForEach(m.artifacts) { file in
                external("Hent "+file.name,r.html_url+"/artifacts/"+String(file.id))
            }
            external("Åbn kørsel på GitHub",r.html_url)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder func jobRow(_ job:Job,source:String) -> some View {
        let state = job.conclusion ?? job.status
        let steps = job.steps ?? []
        Button { selectedJob = selectedJob == job.id ? nil : job.id } label: {
            HStack {
                Image(systemName:symbol(state)).foregroundStyle(color(state))
                VStack(alignment:.leading) {
                    Text(job.name).lineLimit(1)
                    Text((job.runner_name ?? label(state))+(steps.isEmpty ? "" : " · \(steps.filter{$0.status == "completed"}.count)/\(steps.count) trin")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ClockBadge(start:job.started_at,end:job.completed_at,active:job.status == "in_progress")
                Image(systemName:selectedJob == job.id ? "chevron.down" : "chevron.right").font(.caption)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        if selectedJob == job.id {
            ForEach(steps) { step in
                let s = step.conclusion ?? step.status
                Label(step.name,systemImage:symbol(s)).font(.caption).foregroundStyle(color(s))
            }
            HStack {
                external("Vis log",job.html_url)
                if job.status == "completed" { control("Genkør job",.job(job.id,source)) }
            }
        }
    }
}

private struct RunnerLight:View {
    let runner:Runner
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        let moving = runner.online && runner.busy && !reduce
        TimelineView(.animation(minimumInterval:1.0/20,paused:!moving)) { context in
            Circle()
                .fill(!runner.online ? Color.red : (runner.busy ? Color.yellow : Color.mint))
                .opacity(moving ? 0.71 + 0.29*cos(context.date.timeIntervalSinceReferenceDate * .pi / 1.4) : 1)
        }
    }
}

private struct ClockBadge:View {
    let start,end:Date?
    let active:Bool
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) { context in
            let live = active && start != nil
            Label(Check.elapsed(start:start,end:end,active:active,now:context.date),systemImage:live ? "stopwatch" : "clock")
                .font(.system(size:11,weight:.medium,design:.rounded)).monospacedDigit()
                .foregroundStyle(live ? Color.yellow : Color.secondary)
                .padding(.horizontal,7).padding(.vertical,4)
                .background((live ? Color.yellow : Color.white).opacity(0.08),in:Capsule()).fixedSize()
        }
    }
}

struct RunnerBoard:View {
    let groups:[RunnerGroup]
    func title(_ index:Int) -> String {
        let group = groups[index]
        return groups.filter { $0.name.lowercased() == group.name.lowercased() }.count > 1 ? group.repo : group.name
    }
    func runner(_ r:Runner) -> some View {
        let status = !r.online ? "Offline" : (r.busy ? "Aktiv" : "Ledig")
        return HStack(spacing:6) {
            RunnerLight(runner:r).frame(width:9,height:9)
            Text(r.name).font(.system(size:12,weight:.medium))
                .lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
            Text(status).font(.caption).fixedSize()
                .foregroundStyle(!r.online ? Color.red : (r.busy ? Color.yellow : Color.secondary))
        }.help(r.name+" · "+status)
    }
    @State private var expanded = false
    func lights(_ members:[Runner]) -> some View {
        VStack(alignment:.leading,spacing:6) {
            ForEach(Array(stride(from:0,to:members.count,by:10)),id:\.self) { start in
                HStack(spacing:8) {
                    ForEach(members[start..<min(start+10,members.count)]) { r in
                        let description = r.name+" · "+(!r.online ? "Offline" : (r.busy ? "Aktiv" : "Ledig"))
                        RunnerLight(runner:r).frame(width:11,height:11)
                            .help(description).accessibilityLabel(description)
                    }
                }
            }
        }
    }
    func card(_ index:Int) -> some View {
        let group = groups[index]
        let members = group.members
        return Button { expanded.toggle() } label: {
            VStack(alignment:.leading,spacing:11) {
                HStack(spacing:8) {
                    Text(title(index)).font(.system(size:13,weight:.semibold))
                        .lineLimit(1).truncationMode(.middle).help(group.repo)
                    Spacer(minLength:0)
                    Text("\(members.filter(\.online).count)/\(members.count)")
                        .font(.system(size:12).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                }
                if expanded {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(members) { r in runner(r) }
                    }
                } else {
                    lights(members)
                }
            }.padding(.horizontal,12).padding(.vertical,10)
             .frame(maxWidth:.infinity,alignment:.leading)
             .background(Color(red:0.14,green:0.16,blue:0.21),in:RoundedRectangle(cornerRadius:11))
             .overlay(RoundedRectangle(cornerRadius:11).stroke(.white.opacity(0.10)).allowsHitTesting(false))
             .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var body:some View {
        let all = groups.flatMap(\.members)
        let active = all.filter { $0.online && $0.busy }.count
        VStack(spacing:7) {
            Button { expanded.toggle() } label: {
                HStack(spacing:5) {
                    Text("RUNNERS").tracking(1.2).bold()
                    Image(systemName:expanded ? "chevron.up" : "chevron.down")
                    Spacer()
                    Text("\(all.filter(\.online).count)/\(all.count) online")
                    if active > 0 { Text("· \(active) "+(active == 1 ? "aktiv" : "aktive")).foregroundStyle(.yellow) }
                }.font(.caption).foregroundStyle(.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.topLeading),
                                    count:expanded || groups.count == 1 ? 1 : 2),spacing:10) {
                ForEach(groups.indices,id:\.self) { i in card(i) }
            }.padding(.bottom,4)
        }
    }
}

private struct PulseCard<Content:View>:View {
    let tint:Color
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:10) { content }.padding(12)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(LinearGradient(colors:[tint.opacity(0.085),.white.opacity(0.043)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(tint.opacity(0.19)).allowsHitTesting(false))
    }
}

private struct PulseRing:View {
    let tint:Color
    let symbol:String
    var total:Int = 0
    var complete:Int = 0
    var partial = false
    var body:some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.13),lineWidth:3)
            if total > 0 && !partial {
                Circle().trim(from:0,to:CGFloat(complete)/CGFloat(max(total,1)))
                    .stroke(tint,style:StrokeStyle(lineWidth:3,lineCap:.round))
                    .rotationEffect(.degrees(-90))
                Text("\(complete)/\(total)").font(.system(size:12,weight:.bold,design:.rounded))
                    .monospacedDigit().minimumScaleFactor(0.72).lineLimit(1).padding(4)
            } else if total > 0 {
                Text(String(total)).font(.caption.bold())
            } else {
                Image(systemName:symbol)
            }
        }.frame(width:44,height:44).foregroundStyle(tint)
    }
}

private struct ActiveTime:View {
    let start:Date?
    let duration:TimeInterval?
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            Text(TimingHistory.clock(start:start,duration:duration,now:tick.date))
                .font(.system(size:11,weight:.semibold,design:.rounded)).monospacedDigit()
                .foregroundStyle(.yellow).fixedSize()
        }
    }
}

private struct CheckDisclosure<Rows:View>:View {
    let groups:CheckGroups
    let rows:([Check])->Rows
    @State private var completed = false
    @State private var queued = false
    var body:some View {
        HStack {
            if !groups.completed.isEmpty {
                Button { completed.toggle() } label: {
                    Label("\(groups.completed.count) afsluttet",systemImage:completed ? "chevron.up" : "chevron.down")
                }.foregroundStyle(.mint)
            }
            Spacer()
            if !groups.queued.isEmpty {
                Button { queued.toggle() } label: {
                    Label("\(groups.queued.count) i kø",systemImage:queued ? "chevron.up" : "chevron.down")
                }.foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain).font(.caption)
        if completed { rows(groups.completed) }
        if queued { rows(groups.queued) }
    }
}
