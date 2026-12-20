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
    init(m:Model, expandedID:String? = nil, showSettings:Bool = false) {
        self.m = m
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
            if m.account.isEmpty { login }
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
                        .buttonStyle(.borderedProminent).tint(.red).foregroundStyle(.white).disabled(m.sending)
                        .alert("Opdater og genstart GitPulse?",isPresented:$askUpdate) {
                            Button("Annuller",role:.cancel) {}
                            Button("Opdater") { settings = false; m.install() }
                        } message: { Text("Version "+release.version+" hentes fra direhawks/gitpulse.") }
                }
                if !m.account.isEmpty {
                    Button { m.refresh(reload:true) } label: { Image(systemName:"arrow.clockwise") }
                        .help("Opdater alle data").disabled(m.busy || m.sending)
                }
                Button("Afslut") { NSApp.terminate(nil) }.disabled(m.sending)
            }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
        }
        .padding(16).frame(width:490)
        .background(Color(red:0.135,green:0.14,blue:0.16))
        .preferredColorScheme(.dark).environment(\.colorScheme,.dark).tint(.mint)
        .onChange(of:m.repo) { _ in selectedPull = nil; selectedJob = nil }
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
            Text("GitPulse beder om repo-adgang, som giver læse- og skriveadgang til dine tilgængelige repos, også private. Login gemmes i Nøglering.")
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
            Label(m.overview.isEmpty ? "Oversigt · valgt repo" : "Oversigt · "+String(m.overview.count)+" valgte",systemImage:"square.stack")
        }.disabled(m.sending).help(m.overviewRepos.joined(separator:", "))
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
            Text("Pulls og Actions følger altid repoet øverst i appen.").font(.caption).foregroundStyle(.secondary)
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
                                    Text(m.needsLogin ? "Forbind igen" : "GitHub-konto").font(.caption).foregroundStyle(.secondary)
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
        }.frame(height:385)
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
            segments(tabs,selection:$tab)
            if !m.note.isEmpty {
                HStack { Text(m.note).font(.callout); Spacer(); Button("OK") { m.note = "" } }
            }
            if let action = m.command {
                VStack {
                    Text(action.label+" i "+action.target(m.repo)+"?").lineLimit(3)
                    HStack {
                        Button("Annuller") { m.command = nil }
                        Button("Bekræft") { m.perform() }.disabled(m.sending || m.readOnly)
                    }
                }.padding(9).background(dark,in:RoundedRectangle(cornerRadius:9))
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if tab == 0 { fleet; scopeMenu }
                    if tab == 2 { actions }
                    else { pullList }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,16)
            }.frame(height:385).id(String(tab)+m.repo)
        }
    }
    func heading(_ title:String,_ detail:String) -> some View {
        HStack { Text(title); Spacer(); Text(detail) }
            .font(.system(size:10,weight:.semibold)).tracking(1.3).textCase(.uppercase)
            .foregroundStyle(.secondary).padding(.top,5)
    }
    @ViewBuilder var fleet:some View {
        if !m.groups.isEmpty { RunnerBoard(groups:m.groups,repoColor:m.repoColor) }
    }
    @ViewBuilder var pullList:some View {
        let open = tab == 0
        let list = open ? m.pulls : m.merged
        let count = list.filter { $0.signal == .ready }.count
        heading(open ? "Pull requests" : "Senest merged",open ? "\(count) klar" : "\(list.count) af 10")
        if list.isEmpty { Text(m.busy && m.updated == nil ? "Henter…" : (open ? "Ingen åbne pull requests" : "Ingen flettede pull requests")).foregroundStyle(.secondary) }
        ForEach(list) { p in
            pullRow(p)
            if selectedPull == p.id { pullDetails(p) }
            Divider()
        }
    }
    func pullRow(_ p:Pull) -> some View {
        let tint:Color = p.signal == .merged ? .purple : (p.signal == .failed ? .red : (p.signal == .ready ? mint : .yellow))
        return HStack {
            Button { selectedPull = selectedPull == p.id ? nil : p.id } label: {
                HStack {
                    Image(systemName:p.mergedAt == nil ? "arrow.triangle.branch" : "arrow.triangle.merge").foregroundStyle(tint)
                    VStack(alignment:.leading,spacing:2) {
                        Text(p.title).fontWeight(.semibold).lineLimit(2)
                        HStack(spacing:5) {
                            Text((tab == 0 ? p.source+" " : "")+"#\(p.number)")
                                .truncationMode(.middle).help(p.id)
                            if let progress = p.progress {
                                HStack(spacing:4) {
                                    Circle().fill(tint).frame(width:8,height:8)
                                    Text(progress).monospacedDigit().fontWeight(.semibold).foregroundStyle(tint)
                                }.fixedSize().help("Afsluttede checks / i alt")
                            }
                            Text("· "+(p.mergedAt?.formatted() ?? p.summary)).layoutPriority(-1)
                        }.font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if p.signal == .ready && !m.readOnly {
                Button("Merge") { m.command = .merge(p) }.buttonStyle(.borderedProminent)
                    .tint(Color(red:0.13,green:0.49,blue:0.33)).disabled(m.sending)
            } else {
                Text(p.signal == .merged ? "Merged" : (p.signal == .failed ? "Fejl" : (p.signal == .ready ? "Klar" : "Afventer")))
                    .font(.caption.bold()).foregroundStyle(tint).padding(6).background(.white.opacity(0.035),in:RoundedRectangle(cornerRadius:5))
            }
        }.padding(.vertical,3)
    }
    func pullDetails(_ p:Pull) -> some View {
        VStack(alignment:.leading,spacing:7) {
            Text(p.headRefName+" → "+p.baseRefName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            ForEach(p.checks.indices,id:\.self) { i in
                let check = p.checks[i]
                HStack {
                    Image(systemName:check.passed ? "checkmark" : symbol(check.result)).foregroundStyle(check.passed ? mint : color(check.result))
                    Text(check.title).lineLimit(1)
                    Spacer()
                    if let id = check.runID, check.result == "FAILURE" { control("Genkør",.failed(id,p.source)) }
                    ClockBadge(start:check.startedAt,end:check.completedAt,active:check.running)
                }
            }
            let total = p.rollup?.contexts.totalCount ?? 0
            let passed = p.checks.filter(\.passed).count
            let status = p.conflict ? "Konflikter" : (p.mergeable == "MERGEABLE" ? "Ingen konflikter" : p.summary)
            Text(status+" · "+(total == 0 ? "Ingen checks" : (total > p.checks.count ? "Viser \(p.checks.count) af \(total) checks" : "\(passed)/\(total) checks godkendt")))
                .foregroundStyle(.secondary).font(.caption)
            HStack {
                external("Vis kode",p.url+"/files")
                external("Åbn på GitHub",p.url)
            }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(dark,in:RoundedRectangle(cornerRadius:9))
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
        heading("Seneste Actions","\(m.runs.count) af 10")
        if !m.runIssue.isEmpty { Text(m.runIssue).foregroundStyle(.orange) }
        else if m.runs.isEmpty { Text(m.busy ? "Henter…" : "Ingen kørsler").foregroundStyle(.secondary) }
        ForEach(m.runs) { run in
            let state = run.conclusion ?? run.status
            Button {
                selectedJob = nil
                m.selectRun(m.selectedRun == run.id ? nil : run.id)
            } label: {
                HStack {
                    Image(systemName:symbol(state)).foregroundStyle(color(state))
                    VStack(alignment:.leading,spacing:2) {
                        Text(run.name ?? "Workflow").fontWeight(.semibold).lineLimit(1)
                        Text([run.head_branch ?? "",run.display_title ?? ""].filter{!$0.isEmpty}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(label(state)).foregroundStyle(color(state)).font(.caption.bold())
                    Image(systemName:m.selectedRun == run.id ? "chevron.down" : "chevron.right").font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if m.selectedRun == run.id { runDetails(run) }
            Divider()
        }
    }
    func runDetails(_ r:Run) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text((r.created_at ?? r.updated_at).formatted()+" · "+(r.event ?? "Workflow")).font(.caption).foregroundStyle(.secondary)
            HStack {
                if r.active { control("Annuller kørsel",.cancel(r.id)) }
                else {
                    if r.failed { control("Genkør fejlede",.failed(r.id,m.repo)) }
                    control("Genkør alle",.all(r.id))
                }
                if let workflow = r.workflow_id, let ref = r.head_branch { control("Start ny",.dispatch(workflow,ref)) }
            }
            if m.detailBusy && m.jobs.isEmpty { ProgressView().controlSize(.small) }
            if !m.detailIssue.isEmpty { Text(m.detailIssue).foregroundStyle(.orange) }
            ForEach(m.jobs) { job in jobRow(job) }
            ForEach(m.artifacts) { file in
                external("Hent "+file.name,r.html_url+"/artifacts/"+String(file.id))
            }
            external("Åbn kørsel på GitHub",r.html_url)
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(dark,in:RoundedRectangle(cornerRadius:9))
    }
    @ViewBuilder func jobRow(_ job:Job) -> some View {
        let state = job.conclusion ?? job.status
        let steps = job.steps ?? []
        Button { selectedJob = selectedJob == job.id ? nil : job.id } label: {
            HStack {
                Image(systemName:symbol(state)).foregroundStyle(color(state))
                VStack(alignment:.leading) {
                    Text(job.name).lineLimit(1)
                    Text((job.runner_name ?? label(state))+" · \(steps.filter{$0.status == "completed"}.count)/\(steps.count) trin").font(.caption).foregroundStyle(.secondary)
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
                if job.status == "completed" { control("Genkør job",.job(job.id)) }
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
            RoundedRectangle(cornerRadius:3)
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
    let repoColor:(String)->Color
    func title(_ index:Int) -> String {
        let group = groups[index]
        return groups.filter { $0.name.lowercased() == group.name.lowercased() }.count > 1 ? group.repo : group.name
    }
    func tag(_ index:Int) -> some View {
        Text(title(index)).font(.system(size:12,weight:.semibold)).foregroundStyle(repoColor(groups[index].repo))
            .fixedSize(horizontal:false,vertical:true).help(groups[index].repo)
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
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            ForEach(groups.indices,id:\.self) { i in
                if i > 0 { Divider() }
                let members = groups[i].members
                HStack(alignment:.top,spacing:8) {
                    tag(i).frame(width:98,alignment:.leading)
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(members) { r in runner(r) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(11)
        .background(.white.opacity(0.035),in:RoundedRectangle(cornerRadius:10))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(.white.opacity(0.08)))
    }
}
