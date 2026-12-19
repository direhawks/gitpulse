import SwiftUI
import AppKit

struct Panel: View {
    @ObservedObject var m: Model
    @State private var tab = 0
    @State private var settings = false
    @State private var expanded = false
    let tabs = ["Oversigt","Pulls","Actions"]
    @State private var selectedPull:Int?
    @State private var selectedJob:Int?
    @State private var askUpdate = false
    private let mint = Color(red:0.39,green:0.84,blue:0.65)
    private let dark = Color(red:0.09,green:0.095,blue:0.11)
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:31,height:31)
                Text("GitPulse").font(.title2.bold())
                Spacer()
                if !m.repos.isEmpty {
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
            if !m.error.isEmpty { Text(m.error).foregroundStyle(.red).textSelection(.enabled) }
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
        .onChange(of:m.repo) { _ in expanded = false; selectedPull = nil; selectedJob = nil; tab = 0 }
        .onChange(of:tab) { _ in selectedPull = nil; selectedJob = nil; m.selectRun(nil) }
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
    var preferences:some View {
        VStack(alignment:.leading,spacing:12) {
            Label("Logget ind som "+m.account,systemImage:"person.crop.circle").font(.headline)
            Toggle("Skrivebeskyttet tilstand",isOn:$m.readOnly)
            Text("GitPulse "+m.version+" · "+m.updateMessage).font(.caption)
            Button("Søg efter opdateringer") { m.checkUpdate(force:true) }
            if !m.runnerError.isEmpty { Text("Runners · "+m.runnerError).font(.caption) }
            Text("Log ud for at fjerne login fra Nøglering og skifte konto.")
            Link("Administrer adgang på GitHub",destination:URL(string:"https://github.com/settings/applications")!)
            Button("Log ud") { m.logout(); settings = false; tab = 0 }.disabled(m.sending)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func duration(_ s:Int?) -> String {
        guard let s else { return "–" }
        return s < 60 ? "\(s) s" : String(format:"%dm %02ds",s/60,s%60)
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
            HStack(spacing:2) {
                ForEach(tabs.indices,id:\.self) { i in
                    Button { tab = i } label: {
                        Text(tabs[i]).font(.system(size:12,weight:.medium))
                            .frame(maxWidth:.infinity).padding(.vertical,6)
                            .foregroundStyle(tab == i ? Color.white : .white.opacity(0.65))
                            .background(tab == i ? Color.white.opacity(0.19) : .clear,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain)
                }
            }.padding(3).background(dark,in:RoundedRectangle(cornerRadius:9))
            if !m.note.isEmpty {
                HStack { Text(m.note).font(.callout); Spacer(); Button("OK") { m.note = "" } }
            }
            if let action = m.command {
                VStack {
                    Text(action.label+" i "+m.repo+"?").lineLimit(3)
                    HStack {
                        Button("Annuller") { m.command = nil }
                        Button("Bekræft") { m.perform() }.disabled(m.sending || m.readOnly)
                    }
                }.padding(9).background(dark,in:RoundedRectangle(cornerRadius:9))
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if tab == 0 { fleet }
                    if tab == 2 { actions }
                    else { pullList }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,2)
            }.frame(height:385).id(String(tab)+m.repo)
        }
    }
    func heading(_ title:String,_ detail:String) -> some View {
        HStack { Text(title); Spacer(); Text(detail) }
            .font(.system(size:10,weight:.semibold)).tracking(1.3).textCase(.uppercase)
            .foregroundStyle(.secondary).padding(.top,5)
    }
    @ViewBuilder var fleet:some View {
        if !m.runners.isEmpty {
            let online = m.runners.filter(\.online).count
            let active = m.runners.filter { $0.online && $0.busy }.count
            VStack(alignment:.leading,spacing:8) {
                Button { expanded.toggle() } label: {
                    HStack(spacing:6) {
                        Text("\(online)/\(m.runners.count)").bold()+Text(" online")
                        Spacer()
                        HStack(spacing:4) {
                            ForEach(m.runners.prefix(12)) { r in
                                RoundedRectangle(cornerRadius:3).fill(r.online ? mint : Color.red)
                                    .frame(width:10,height:10).help(r.name)
                            }
                        }
                        if m.runners.count > 12 { Text("+\(m.runners.count-12)") }
                        Spacer()
                        Text("\(active) aktive").foregroundStyle(.secondary)
                        Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if expanded {
                    ForEach(m.runners) { r in
                        HStack {
                            Circle().fill(r.online ? mint : Color.red).frame(width:7,height:7)
                            Text(r.name); Spacer()
                            Text(!r.online ? "Offline" : (r.busy ? "Aktiv" : "Ledig")).foregroundStyle(.secondary)
                        }.font(.callout)
                    }
                }
            }.padding(12).background(.white.opacity(0.025),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(.white.opacity(0.07)))
        }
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
                        Text("#\(p.id) · "+(p.mergedAt?.formatted() ?? p.summary)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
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
                    if let id = check.runID, check.result == "FAILURE" { control("Genkør",.failed(id)) }
                    if let link = check.link { external("Detaljer",link) }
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
                    if r.failed { control("Genkør fejlede",.failed(r.id)) }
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
                Text(duration(job.seconds)).monospacedDigit()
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
