import SwiftUI
import AppKit

enum Command {
    case merge(Pull), retry(Run)
    var label:String {
        switch self {
        case .merge(let p): return "Flet PR #\(p.id) · \(p.title)"
        case .retry(let r): return "Genkør fejlede jobs · \(r.name ?? "Workflow") #\(r.id)"
        }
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
    @Published var runners:[Runner] = []
    @Published var runnerError = ""
    @Published var pulls:[Pull] = []
    @Published var merged:[Pull] = []
    @Published var runs:[Run] = []
    @Published var jobs:[Job] = []
    @Published var updated:Date?
    @Published var command:Command?
    @Published var sending = false
    var pin: (Bool)->Void = { _ in }
    var indicator: (NSColor)->Void = { _ in }
    private var api:GitHub?
    private var work:Task<Void,Never>?
    private var loginTask:Task<Void,Never>?
    private var timer:Task<Void,Never>?
    private var lastRepos = Date.distantPast
    private var lastHistory = Date.distantPast
    private var cache:[Int:(Date,[Job])] = [:]
    private var savedKey:String { "repo."+account }
    var valid:Bool {
        client.trimmingCharacters(in:.whitespacesAndNewlines).range(of:"^[A-Za-z0-9._-]{10,32}$",options:.regularExpression) != nil
    }
    func restore() {
        do { if let token = try Vault.read() { connect(token) } }
        catch { self.error = error.localizedDescription }
    }
    func connect(_ token:String) {
        api = GitHub(token:token)
        account = "…"
        refresh()
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { return }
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
                try Vault.save(token)
                connect(token)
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
        timer?.cancel()
        work?.cancel()
        api = nil
        account = ""
        repos = []
        lastRepos = .distantPast
        clear()
    }
    func clear() {
        work?.cancel()
        busy = false
        repo = ""
        runners = []; pulls = []; merged = []; runs = []; jobs = []; cache = [:]
        runnerError = ""; error = ""; note = ""; updated = nil; command = nil
        lastHistory = .distantPast
        indicator(.labelColor)
    }
    func select(_ name:String) {
        guard !sending, repos.contains(name), repo != name else { return }
        clear()
        repo = name
        UserDefaults.standard.set(name,forKey:savedKey)
        refresh()
    }
    func refresh(reload:Bool = false) {
        guard let api, !busy, !sending else { return }
        busy = true
        work = Task {
            defer { if !Task.isCancelled { busy = false } }
            do {
                if account == "…" {
                    let user:Account = try await api.get("/user")
                    try Task.checkCancellation()
                    account = user.login
                }
                if reload || repos.isEmpty || Date().timeIntervalSince(lastRepos) > 300 {
                    let names = try await api.repositories()
                    try Task.checkCancellation()
                    repos = names
                    lastRepos = Date()
                    if !names.contains(repo) {
                        let saved = UserDefaults.standard.string(forKey:savedKey) ?? ""
                        let next = names.contains(saved) ? saved : (names.first(where: { $0.hasSuffix("/meridian") }) ?? names.first ?? "")
                        if !repo.isEmpty { clear(); repo = next; refresh(); return }
                        repo = next
                    }
                }
                guard !repo.isEmpty else { throw Problem("Ingen tilgængelige repositories.") }
                let base = "/repos/"+repo
                async let prs:[Pull] = api.get(base+"/pulls?per_page=50&sort=updated&direction=desc")
                async let flows:Runs = api.get(base+"/actions/runs?per_page=20")
                let (open,list) = try await (prs,flows)
                try Task.checkCancellation()
                pulls = open
                runs = list.workflow_runs
                do {
                    let fleet:Fleet = try await api.get(base+"/actions/runners?per_page=100")
                    try Task.checkCancellation()
                    runners = fleet.runners.sorted { $0.name < $1.name }
                    runnerError = ""
                } catch {
                    try Task.checkCancellation()
                    runners = []
                    runnerError = "Runners · "+error.localizedDescription
                }
                if reload || Date().timeIntervalSince(lastHistory) > 60 {
                    let closed:[Pull] = try await api.get(base+"/pulls?state=closed&per_page=20&sort=updated&direction=desc")
                    try Task.checkCancellation()
                    merged = closed.filter { $0.merged_at != nil }
                    lastHistory = Date()
                }
                var all:[Job] = []
                let recent = Array(runs.prefix(6))
                cache = cache.filter { k,_ in recent.contains { $0.id == k } }
                for run in recent {
                    if !run.active, let old = cache[run.id], old.0 == run.updated_at {
                        all += old.1
                    } else {
                        let page:Jobs = try await api.get(base+"/actions/runs/\(run.id)/jobs?per_page=100")
                        try Task.checkCancellation()
                        all += page.jobs
                        if !run.active { cache[run.id] = (run.updated_at,page.jobs) }
                    }
                }
                jobs = all.filter { $0.status != "completed" } + all.filter { $0.status == "completed" }
                updated = Date()
                self.error = ""
                let latest = runs.first
                let color:NSColor
                if runs.contains(where: \.active) { color = .systemYellow }
                else if latest?.failed == true { color = .systemRed }
                else if let date = merged.first?.merged_at, Date().timeIntervalSince(date) < 120 { color = .systemPurple }
                else if latest?.conclusion == "success" { color = .systemGreen }
                else { color = .labelColor }
                indicator(color)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription; indicator(.systemRed) }
            }
        }
    }
    func perform() {
        guard let action = command, let api, !sending else { return }
        let target = repo
        command = nil
        sending = true
        note = ""
        Task {
            do {
                switch action {
                case .merge(let p): try await api.merge(target,p); note = "PR #\(p.id) flettet."
                case .retry(let r): try await api.retry(target,r); note = "Genkørsel bestilt."
                }
                lastHistory = .distantPast
                cache = [:]
            } catch { note = error.localizedDescription }
            sending = false
            refresh()
        }
    }
}
