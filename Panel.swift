import SwiftUI
import AppKit

struct Panel: View {
    @ObservedObject var m: Model
    @State private var tab = 0
    @State private var settings = false
    @State private var expanded = false
    let tabs = ["Oversigt","Pulls","Actions","Performance","Historik"]
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:38,height:38)
                Text("GitPulse").font(.title2.bold())
                Spacer()
                if !m.repos.isEmpty {
                    Picker("Repository",selection:Binding(get:{m.repo},set:{m.select($0)})) {
                        ForEach(m.repos,id:\.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(maxWidth:250).disabled(m.sending)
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
                else { Text("GitPulse 1.0") }
                Spacer()
                if !m.account.isEmpty {
                    Button { m.refresh(reload:true) } label: { Image(systemName:"arrow.clockwise") }
                        .help("Opdater alle data").disabled(m.busy || m.sending)
                }
                Button("Afslut") { NSApp.terminate(nil) }.disabled(m.sending)
            }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
        }
        .padding(16).frame(width:490)
        .background(LinearGradient(colors:[Color(red:0.16,green:0.18,blue:0.21),Color(red:0.12,green:0.13,blue:0.15)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .preferredColorScheme(.dark).environment(\.colorScheme,.dark).tint(.mint)
        .onChange(of:m.repo) { _ in expanded = false }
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
            Text("Det valgte repository opdateres hvert 20. sekund. Valget huskes for denne konto.")
            Text("Log ud for at fjerne login fra Nøglering og skifte konto.")
            Link("Administrer adgang på GitHub",destination:URL(string:"https://github.com/settings/applications")!)
            Button("Log ud") { m.logout(); settings = false; tab = 0 }.disabled(m.sending)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var dashboard:some View {
        VStack(spacing:10) {
            Picker("Visning",selection:$tab) {
                ForEach(tabs.indices,id:\.self) { i in Text(tabs[i]).tag(i) }
            }.pickerStyle(.segmented).labelsHidden()
            if !m.note.isEmpty {
                HStack { Text(m.note); Spacer(); Button("OK") { m.note = "" } }
            }
            if let action = m.command {
                VStack {
                    Text(action.label+" i "+m.repo+"?").lineLimit(3)
                    HStack {
                        Button("Annuller") { m.command = nil }
                        Button("Bekræft") { m.perform() }.disabled(m.sending)
                    }
                }.padding(9).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if tab == 0 { fleet }
                    if tab < 2 { pullList }
                    if tab == 0 || tab == 2 { actions }
                    if tab == 3 { performance }
                    if tab == 4 { history }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,5)
            }.frame(height:420).id(String(tab)+m.repo)
        }
    }
    func heading(_ title:String,_ detail:String) -> some View {
        HStack {
            Text(title).bold()
            Spacer()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }.padding(.top,3)
    }
    @ViewBuilder var fleet:some View {
        if !m.runnerError.isEmpty { Text(m.runnerError).font(.caption).foregroundStyle(.orange) }
        else if !m.runners.isEmpty {
            heading("Runners","\(m.runners.filter(\.online).count) af \(m.runners.count) online")
            LazyVGrid(columns:[GridItem(.adaptive(minimum:127))],alignment:.leading) {
                ForEach(m.runners.prefix(expanded ? m.runners.count : 3)) { r in
                    HStack(spacing:5) {
                        Circle().fill(!r.online ? Color.red : (r.busy ? Color.yellow : Color.mint)).frame(width:7,height:7)
                        Text(r.name).lineLimit(1).truncationMode(.middle)
                        Text(!r.online ? "Offline" : (r.busy ? "Aktiv" : "Ledig")).foregroundStyle(.secondary)
                    }.font(.caption).help(r.name)
                }
            }.padding(10).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:9))
            if m.runners.count > 3 { Button(expanded ? "Vis færre" : "Vis alle runners") { expanded.toggle() } }
        }
    }
    @ViewBuilder var pullList:some View {
        heading("Pull requests",String(m.pulls.count)+" åbne")
        if m.pulls.isEmpty { empty("Ingen åbne pull requests") }
        ForEach(m.pulls.prefix(tab == 0 ? 2 : 50)) { p in
            HStack {
                row(p.title,"#\(p.id) · "+(p.draft == true ? "Kladde" : "Åben"),p.html_url,"arrow.triangle.branch",.blue)
                if p.draft != true { Button("Flet") { m.command = .merge(p) }.disabled(m.sending) }
            }
        }
    }
    func empty(_ text:String) -> some View {
        Text(m.updated == nil && m.busy ? "Henter…" : text).font(.callout).foregroundStyle(.secondary)
    }
    @ViewBuilder var actions:some View {
        heading("Actions","\(m.runs.filter(\.active).count) aktive workflows")
        if m.jobs.isEmpty && m.runs.isEmpty { empty("Ingen kørsler") }
        if tab == 2 || m.jobs.isEmpty {
            ForEach(m.runs) { run in
                HStack {
                    runRow(run)
                    if run.failed {
                        Button("Genkør fejlede") { m.command = .retry(run) }.disabled(m.sending)
                    }
                }
            }
            if !m.jobs.isEmpty { heading("Jobs","Seneste seks kørsler") }
        }
        ForEach(m.jobs.prefix(tab == 0 ? (m.runners.isEmpty ? 6 : 4) : m.jobs.count)) { job in
            let state = job.conclusion ?? job.status
            HStack {
                row(job.name,[job.runner_name ?? "",label(state)].filter{ !$0.isEmpty }.joined(separator:" · "),job.html_url,symbol(state),color(state))
                Text(duration(job.seconds)).monospacedDigit().foregroundStyle(color(state))
            }
        }
    }
    @ViewBuilder var history:some View {
        heading("Flettede pull requests","Senest opdaterede")
        if m.merged.isEmpty { empty("Ingen nylige fletninger") }
        ForEach(m.merged) { p in
            row(p.title,"#\(p.id) · "+(p.merged_at?.formatted() ?? ""),p.html_url,"arrow.triangle.merge",.purple)
        }
        heading("Afsluttede workflows","")
        ForEach(m.runs.filter{ !$0.active }) { run in runRow(run) }
    }
    @ViewBuilder var performance:some View {
        let finished = m.jobs.filter { $0.completed_at != nil && $0.seconds != nil }
        let peak = max(1,finished.compactMap(\.seconds).max() ?? 1)
        heading("Jobtid","Seneste seks kørsler")
        if finished.isEmpty { empty("Ingen målte jobtider endnu") }
        ForEach(finished) { job in
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(job.name).lineLimit(1)
                    Spacer()
                    Text(job.started_at?.formatted() ?? "").font(.caption).foregroundStyle(.secondary)
                    Text(duration(job.seconds)).monospacedDigit()
                }
                ProgressView(value:Double(job.seconds ?? 0),total:Double(peak)).tint(color(job.conclusion ?? ""))
            }
        }
    }
    func runRow(_ run:Run) -> some View {
        let state = run.conclusion ?? run.status
        return row(run.name ?? "Workflow",label(state)+" · "+(run.head_branch ?? "")+" · "+run.updated_at.formatted(),run.html_url,symbol(state),color(state))
    }
    func row(_ title:String,_ subtitle:String,_ address:String,_ icon:String,_ tint:Color) -> some View {
        Button {
            if let url = URL(string:address), url.scheme == "https", url.host == "github.com" { NSWorkspace.shared.open(url) }
        } label: {
            HStack {
                Image(systemName:icon).foregroundStyle(tint).frame(width:20)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).lineLimit(1).fontWeight(.medium)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(title)
    }
    func duration(_ s:Int?) -> String {
        guard let s else { return "–" }
        return s < 60 ? "\(s) s" : String(format:"%dm %02ds",s/60,s%60)
    }
    func label(_ s:String) -> String {
        ["success":"Gennemført","failure":"Fejlet","in_progress":"Kører","queued":"I kø","cancelled":"Annulleret","skipped":"Sprunget over","waiting":"Venter","timed_out":"Tidsgrænse nået"][s] ?? s
    }
    func color(_ s:String) -> Color {
        switch s {
        case "success": return .mint
        case "failure","timed_out","action_required": return .red
        case "in_progress","queued","waiting": return .yellow
        default: return .secondary
        }
    }
    func symbol(_ s:String) -> String {
        switch s {
        case "success": return "checkmark.circle"
        case "failure","timed_out","action_required": return "xmark.circle"
        default: return "clock"
        }
    }
}
