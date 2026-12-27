import SwiftUI
import AppKit

enum Command {
    case merge(Pull), failed(Int,String), all(Int,String), job(Int,String), cancel(Int,String), dispatch(Int,String,String)
    var target:String {
        switch self {
        case .merge(let p): return p.source
        case .failed(_,let source), .all(_,let source), .job(_,let source), .cancel(_,let source),
             .dispatch(_,_,let source): return source
        }
    }
    var label:String {
        switch self {
        case .merge(let p): return "Merge #\(p.number) · \(p.title)"
        case .failed(let id,_): return "Genkør fejlede jobs i #\(id)"
        case .all(let id,_): return "Genkør alle jobs i #\(id)"
        case .job(let id,_): return "Genkør job #\(id) og berørte jobs"
        case .cancel(let id,_): return "Stop kørsel #\(id)"
        case .dispatch(_,let ref,_): return "Start en ny kørsel på \(ref)"
        }
    }
    func send(_ api:GitHub,_ repo:String) async throws {
        var path:String
        var body:[String:String]?
        switch self {
        case .merge(let p): return try await api.merge(repo,p)
        case .failed(let id,_): path = "runs/\(id)/rerun-failed-jobs"
        case .all(let id,_): path = "runs/\(id)/rerun"
        case .job(let id,_): path = "jobs/\(id)/rerun"
        case .cancel(let id,_): path = "runs/\(id)/cancel"
        case .dispatch(let id,let ref,_): path = "workflows/\(id)/dispatches"; body = ["ref":ref]
        }
        _ = try await GitHub.request("https://api.github.com/repos/"+repo+"/actions/"+path,token:api.token,method:"POST",body:body)
    }
}

@MainActor final class Model: ObservableObject {
    @Published var client = UserDefaults.standard.string(forKey:"clientID") ?? ""
    @Published var code = ""
    @Published var account = ""
    @Published var loggingIn = false
    @Published var busy = false
    @Published var error = ""
    @Published var note = ""
    @Published var repo = ""
    @Published var repos:[String] = []
    @Published var groups:[RunnerGroup] = []
    @Published var runnerError = ""
    @Published var pulls:[Pull] = []
    @Published var timings:[String:TimingHistory] = [:]
    private var sampledAt:[String:Date] = [:]
    func loadTimings(for pull:Pull) async {
        let source = pull.source
        guard let api, pull.mergedAt == nil, pull.checks.contains(where: { $0.running }),
              Date().timeIntervalSince(sampledAt[source] ?? .distantPast) > 300 else { return }
        let history = try? await api.pullList(source,merged:true)
        guard !Task.isCancelled, self.api?.token == api.token else { return }
        sampledAt[source] = Date()
        if let history { timings[source] = TimingHistory(history.flatMap(\.checks)) }
    }
    @Published private(set) var pullFilter = HistoryFilter()
    @Published private(set) var actionFilter = HistoryFilter()
    private var pullCache:HistoryCache<Pull>?
    private var runCache:[String:HistoryCache<Run>] = [:]
    func historyFilter(_ tab:Int) -> HistoryFilter { tab == 1 ? pullFilter : actionFilter }
    func historyRepos(_ tab:Int) -> [String] {
        historyFilter(tab).repositories(current:repo,selected:overviewRepos)
    }
    private func normalizeHistory() {
        pullFilter = pullFilter.normalized(selected:overviewRepos)
        actionFilter = actionFilter.normalized(selected:overviewRepos)
        if account != "" && account != "…" {
            pullFilter.save("pulls",account:account)
            actionFilter.save("actions",account:account)
        }
    }
    func setHistory(_ tab:Int,scope:String? = nil,limit:Int? = nil) {
        guard !sending, tab == 1 || tab == 2, !account.isEmpty, account != "…" else { return }
        var filter = historyFilter(tab)
        if let scope { filter.scope = scope }
        if let limit { filter.limit = limit }
        filter = filter.normalized(selected:overviewRepos)
        guard filter != historyFilter(tab) else { return }
        if tab == 1 {
            pullFilter = filter
            filter.save("pulls",account:account)
            merged = []
        } else {
            actionFilter = filter
            filter.save("actions",account:account)
            runs = []; runIssue = ""; selectRun(nil)
        }
        command = nil
        work?.cancel(); busy = false
        refresh()
    }
    private func clearHistory() {
        merged = []; runs = []; runIssue = ""; selectRun(nil); command = nil
    }
    @Published var merged:[Pull] = []
    @Published var runs:[Run] = []
    @Published var jobs:[Job] = []
    @Published var updated:Date?
    @Published var command:Command?
    @Published var sending = false
    var pin: (Bool)->Void = { _ in }
    var indicator: (NSColor)->Void = { _ in }
    private var api:GitHub?
    private var credentials:Credentials?
    private var renewal:Task<Void,Never>?
    private var retryAfter = Date.distantPast
    private var recovery = LoginRecovery()
    @Published var savePending = false
    @Published var needsLogin = false
    var loginStatus:String {
        if needsLogin { return "Forbind igen" }
        if savePending { return "Login er ikke gemt" }
        return credentials?.refresh == nil ? "Uden automatisk fornyelse" : "Automatisk fornyelse"
    }
    private var work:Task<Void,Never>?
    private var loginTask:Task<Void,Never>?
    private var timer:Task<Void,Never>?
    private var lastRepos = Date.distantPast
    var visible = false
    private var tab = 0
    func changeTab(_ value:Int) {
        tab = value
        command = nil
        work?.cancel()
        busy = false
        refresh()
    }
    @Published var readOnly = UserDefaults.standard.bool(forKey:"readOnly") {
        didSet { UserDefaults.standard.set(readOnly,forKey:"readOnly"); command = nil }
    }
    @Published var release:Release?
    @Published var updateMessage = ""
    @Published var runIssue = ""
    @Published var detailIssue = ""
    @Published var artifacts:[Artifact] = []
    @Published var selectedRun:Int?
    @Published var detailBusy = false
    private var detailTask:Task<Void,Never>?
    private var updateTask:Task<Void,Never>?
    private var lastUpdate = Date.distantPast


    var version:String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.10.6" }

    @Published var overview:[String] = []
    static let intervals = [1,5,10,30,60,120]
    static func toggled(_ name:String,in names:[String]) -> [String] {
        names.contains(name) ? names.filter { $0 != name } : names + [name]
    }
    func repoLabel(_ name:String) -> String {
        let short = name.split(separator:"/").last
        return repos.filter { $0.split(separator:"/").last == short }.count > 1 ? name : String(short ?? "")
    }
    func repoColor(_ name:String) -> Color {
        let colors:[Color] = [.mint,.purple,.pink,.blue,.orange,.cyan]
        return colors[(repos.firstIndex(of:name) ?? 0) % colors.count]
    }
    @Published var interval = Model.intervals.first { $0 == UserDefaults.standard.integer(forKey:"poll") } ?? 10 {
        didSet { UserDefaults.standard.set(interval,forKey:"poll"); schedule() }
    }
    var overviewRepos:[String] { overview.isEmpty ? (repo.isEmpty ? [] : [repo]) : overview }
    func choose(_ names:[String]) {
        guard !sending else { return }
        overview = names
        UserDefaults.standard.set(names,forKey:"overview."+account)
        work?.cancel(); busy = false; pulls = []; groups = []; runnerError = ""; clearHistory()
        normalizeHistory()
        indicator(.labelColor)
        refresh()
    }
    private var savedKey:String { "repo."+account }
    var valid:Bool {
        client.trimmingCharacters(in:.whitespacesAndNewlines).range(of:"^[A-Za-z0-9._-]{10,32}$",options:.regularExpression) != nil
    }
    @Published var retryVault = false
    func restore() {
        guard api == nil, !loggingIn else { return }
        retryVault = false
        error = ""
        do { if let token = try Vault.read() { connect(token) } }
        catch { retryVault = true; self.error = error.localizedDescription }
    }
    func connect(_ token:Credentials) {
        recovery.accepted()
        credentials = token
        api = GitHub(token:token.access)
        needsLogin = false
        retryAfter = .distantPast
        account = "…"
        refresh()
        schedule()
    }
    func saveLogin() {
        guard let credentials else { return }
        do {
            try Vault.save(credentials)
            savePending = false
        } catch { savePending = true }
    }
    private func reconnectRequired() {
        needsLogin = true
        error = Reconnect().localizedDescription
    }
    private func confirmRejection() {
        if recovery.rejected(at:Date()) { reconnectRequired(); return }
        retryAfter = recovery.verifyAfter ?? Date()
        error = "Kontrollerer automatisk GitHub-login igen om 30 sek."
    }
    private func renewLogin() {
        guard renewal == nil else { return }
        guard let key = credentials?.refresh, valid else { confirmRejection(); return }
        renewal = Task {
            defer { if !Task.isCancelled { renewal = nil } }
            do {
                let next = try await GitHub.renew(client,key)
                try Task.checkCancellation()
                credentials = next
                api = GitHub(token:next.access)
                recovery.accepted()
                saveLogin()
                retryAfter = .distantPast
                needsLogin = false
                error = ""
                renewal = nil
                refresh(reload:true)
            } catch {
                guard !Task.isCancelled else { return }
                if error is Reconnect { reconnectRequired() }
                else if error is Unauthorized { confirmRejection() }
                else {
                    retryAfter = Date().addingTimeInterval(30)
                    self.error = error.localizedDescription
                }
            }
        }
    }
    private var minimumDelay:Int {
        // Keep headroom for repository lists, pagination and other clients.
        let batches = (overviewRepos.count+7)/8
        let graph = batches + (visible && tab == 1 ? (historyRepos(1).count+7)/8 : 0)
        let detail = selectedRun != nil && runs.contains { $0.id == selectedRun && $0.active } ? 1 : 0
        let rest = visible && tab == 2 ? historyRepos(2).count + detail : 1
        return max(graph,rest,visible && tab == 0 ? overviewRepos.count : 1)
    }
    func schedule() {
        timer?.cancel()

        timer = Task { [weak self] in
            while !Task.isCancelled {
                let desired = self?.interval ?? 10
                let seconds = max(desired,self?.minimumDelay ?? 1)
                do { try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000) } catch { return }
                self?.refresh()
            }
        }
    }
    func login() {
        guard valid, !loggingIn else { return }
        let id = client.trimmingCharacters(in:.whitespacesAndNewlines)
        client = id
        UserDefaults.standard.set(id,forKey:"clientID")
        error = ""
        retryVault = false
        loggingIn = true
        loginTask = Task {
            do {
                let d = try await GitHub.start(id)
                try Task.checkCancellation()
                pin(true)
                code = d.user_code
                openDevice()
                let token = try await GitHub.wait(id,d)
                try Task.checkCancellation()
                connect(token)
                saveLogin()
            } catch {
                if Task.isCancelled { return }
                self.error = error.localizedDescription
            }
            pin(false)
            loggingIn = false
            code = ""
        }
    }
    func openDevice() { NSWorkspace.shared.open(URL(string:"https://github.com/login/device")!) }
    func cancel() { pin(false); loginTask?.cancel(); loggingIn = false; code = "" }
    func logout() {
        guard !sending else { return }
        do { try Vault.remove() } catch { self.error = error.localizedDescription; return }
        disconnect()
    }
    func reconnect() {
        guard !sending, needsLogin else { return }
        disconnect()
        if valid { login() }
    }
    private func disconnect() {
        renewal?.cancel()
        renewal = nil
        credentials = nil
        savePending = false
        recovery.accepted()
        needsLogin = false
        timer?.cancel()
        work?.cancel()
        updateTask?.cancel(); lastUpdate = .distantPast; release = nil; updateMessage = ""
        timings = [:]; sampledAt = [:]
        pullCache = nil; runCache = [:]; pullFilter = HistoryFilter(); actionFilter = HistoryFilter()
        api = nil
        account = ""
        overview = []
        repos = []
        lastRepos = .distantPast
        clear()
    }
    func clear() {
        work?.cancel()
        busy = false
        repo = ""
        groups = []; pulls = []; merged = []; runs = []; selectRun(nil); runIssue = ""
        runnerError = ""; error = ""; note = ""; updated = nil; command = nil

        indicator(.labelColor)
    }
    func select(_ name:String) {
        guard !sending, repos.contains(name), repo != name else { return }
        clear()
        repo = name
        normalizeHistory()
        UserDefaults.standard.set(name,forKey:savedKey)
        refresh()
    }
    func refresh(reload:Bool = false) {
        guard let api, !busy, !sending, !needsLogin, renewal == nil, reload || Date() >= retryAfter else { return }
        if let due = recovery.verifyAfter, Date() < due { return }
        if credentials?.renewalDue == true { renewLogin(); return }
        checkUpdate(force:reload)
        busy = true
        work = Task {
            defer { if !Task.isCancelled { busy = false } }
            do {
                if account == "…" || recovery.verifyAfter != nil {
                    let user:Account = try await api.get("/user")
                    try Task.checkCancellation()
                    recovery.accepted()
                    retryAfter = .distantPast
                    error = ""
                    if account != user.login {
                        account = user.login
                        pullFilter = HistoryFilter.load("pulls",account:account)
                        actionFilter = HistoryFilter.load("actions",account:account)
                        pullCache = nil; runCache = [:]; clearHistory()
                    }
                }
                if reload || repos.isEmpty || Date().timeIntervalSince(lastRepos) > 300 {
                    let names = try await api.repositories()
                    try Task.checkCancellation()
                    let previousPulls = historyRepos(1), previousRuns = historyRepos(2)
                    repos = names
                    overview = (UserDefaults.standard.stringArray(forKey:"overview."+account) ?? []).filter(names.contains)
                    lastRepos = Date()
                    if !names.contains(repo) {
                        let saved = UserDefaults.standard.string(forKey:savedKey) ?? ""
                        let next = names.contains(saved) ? saved : (names.first ?? "")
                        if !repo.isEmpty { clear(); repo = next; normalizeHistory(); refresh(); return }
                        repo = next
                    }
                    normalizeHistory()
                    if previousPulls != historyRepos(1) || previousRuns != historyRepos(2) { clearHistory() }
                    runCache = runCache.filter { names.contains($0.key) }
                }
                guard !repo.isEmpty else { throw Problem("Ingen tilgængelige repositories.") }
                var open = pulls
                do {
                    open = try await api.pullBatch(overviewRepos)
                    try Task.checkCancellation()
                    needsLogin = false
                    self.error = ""
                }
                catch let failure as Reconnect { throw failure }
                catch { try Task.checkCancellation(); self.error = error.localizedDescription }
                try Task.checkCancellation()

                pulls = open
                switch Pull.menu(open) {
                case .failed: indicator(.systemRed)
                case .waiting: indicator(.systemYellow)
                case .ready: indicator(.systemGreen)
                default: indicator(.labelColor)
                }
                if self.error.isEmpty { updated = Date() }
                if visible && tab == 1 {
                    let sources = historyRepos(1).sorted(), limit = pullFilter.limit
                    let age = TimeInterval(max(interval,minimumDelay))
                    if !reload, let cache = pullCache, cache.usable(repositories:sources,limit:limit,maxAge:age) {
                        merged = Array(cache.items.prefix(limit))
                    } else {
                        let past = try await api.pullBatch(sources,merged:true,limit:limit)
                        try Task.checkCancellation()
                        pullCache = HistoryCache(repositories:sources,limit:limit,items:past,fetched:Date())
                        merged = past
                    }

                }
                if visible && tab == 0 {
                    let result = try await api.groups(overviewRepos)
                    try Task.checkCancellation()
                    groups = result.0
                    runnerError = result.1
                }
                if visible && tab == 2 {
                    do {
                        let sources = historyRepos(2), limit = actionFilter.limit
                        let age = TimeInterval(max(interval,minimumDelay))
                        var candidates = [Run]()
                        var pending = [String]()
                        for source in sources {
                            if !reload, let cache = runCache[source],
                               cache.usable(repositories:[source],limit:limit,maxAge:age) {
                                candidates += cache.items
                            } else { pending.append(source) }
                        }
                        // Limit parallel requests to avoid secondary rate limits.
                        while !pending.isEmpty {
                            let batch = Array(pending.prefix(4))
                            pending.removeFirst(batch.count)
                            let results = try await withThrowingTaskGroup(of:(String,[Run]).self) { group in
                                for source in batch {
                                    group.addTask { (source,try await api.recentRuns(source,limit:limit)) }
                                }
                                var results = [(String,[Run])]()
                                for try await result in group { results.append(result) }
                                return results
                            }
                            try Task.checkCancellation()
                            for (source,items) in results {
                                runCache[source] = HistoryCache(repositories:[source],limit:limit,items:items,fetched:Date())
                                candidates += items
                            }
                        }
                        let recent = GitHub.runHistory(candidates,limit:limit)
                        try Task.checkCancellation()
                        let old = runs.first { $0.id == selectedRun }
                        runs = recent
                        runIssue = ""

                        if let id = selectedRun {
                            if let new = runs.first(where:{ $0.id == id }) {
                                if !detailBusy && (reload || new.active || old?.updated_at != new.updated_at || old?.active == true) { loadRun(id) }
                            } else { selectRun(nil) }
                        }
                    } catch let failure as Reconnect { throw failure }
                    catch { try Task.checkCancellation(); runIssue = error.localizedDescription }
                }
            } catch {
                guard !Task.isCancelled else { return }
                if error is Reconnect { renewLogin() }
                else { self.error = error.localizedDescription }
            }
        }
    }
    func selectRun(_ id:Int?) {
        detailTask?.cancel()
        jobs = []; artifacts = []; detailIssue = ""; detailBusy = false
        selectedRun = id
        if let id { loadRun(id) }
    }
    func loadRun(_ id:Int) {
        guard let api, !detailBusy, let run = runs.first(where:{ $0.id == id }),
              historyRepos(2).contains(where:{ $0.lowercased() == run.source.lowercased() }) else { return }
        detailBusy = true
        let needFiles = jobs.isEmpty || runs.first(where: { $0.id == id })?.active != true
        let path = "/repos/\(run.source)/actions/runs/\(id)"
        detailTask = Task {
            defer { if !Task.isCancelled { detailBusy = false } }
            do {
                let list = try await api.jobList(path)
                try Task.checkCancellation()
                jobs = list
                if !needFiles { return }
                let files:Artifacts = try await api.get(path+"/artifacts?per_page=100")
                try Task.checkCancellation()
                artifacts = files.artifacts.filter { !$0.expired }
                detailIssue = ""
            } catch { if !Task.isCancelled { detailIssue = error.localizedDescription } }
        }
    }
    func perform() {
        guard !readOnly, let action = command, let api, !sending, renewal == nil, !needsLogin else { return }
        let target = action.target
        guard repos.contains(where:{ $0.lowercased() == target.lowercased() }) else { command = nil; return }
        command = nil
        sending = true
        note = ""
        Task {
            do {
                try await action.send(api,target)
                note = "GitHub har accepteret handlingen."


            } catch { note = error.localizedDescription }
            sending = false
            pullCache = nil; runCache = [:]
            work?.cancel()
            busy = false
            refresh(reload:true)
        }
    }
    func checkUpdate(force:Bool) {
        guard let api, force || Date().timeIntervalSince(lastUpdate) > 900 else { return }
        lastUpdate = Date()
        updateTask?.cancel()
        updateTask = Task {
            do {
                let item = try await Release.latest(api)
                try Task.checkCancellation()
                release = item.newer(than:version) ? item : nil
                updateMessage = release == nil ? "Du har den nyeste version." : "Ny version: "+item.version
            } catch { if !Task.isCancelled { updateMessage = "Kan ikke søge efter opdateringer. Kontrollér adgang til direhawks/gitpulse." } }
        }
    }
    func install() {
        guard let api, let update = release, !sending, renewal == nil, !savePending, update.newer(than:version) else { return }
        sending = true
        note = "Henter og kontrollerer GitPulse "+update.version+"…"
        let target = Bundle.main.bundleURL
        Task {
            do {
                let files = try await update.sources(api)
                note = "Bygger og tester GitPulse på din Mac…"
                let backup = try await Task.detached {
                    try update.install(files,target:target)
                }.value
                do {
                    let config = NSWorkspace.OpenConfiguration()
                    config.createsNewApplicationInstance = true
                    _ = try await NSWorkspace.shared.openApplication(at:target,configuration:config)
                    try? FileManager.default.removeItem(at:backup)
                    NSApp.terminate(nil)
                } catch {
                    _ = try FileManager.default.replaceItemAt(target,withItemAt:backup)
                    throw Problem("Genstart mislykkedes. Den tidligere version er gendannet.")
                }
            } catch { note = error.localizedDescription; sending = false }
        }
    }
}
