import Foundation
import Security

struct Problem: LocalizedError {
    let text: String
    var errorDescription: String? { text }
    init(_ text: String) { self.text = text }
}

enum Vault {
    static let query: [String:Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dk.direhawks.GitPulse",
        kSecAttrAccount as String: "github.com"
    ]
    static func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw Problem("Kunne ikke åbne Nøglering (\(status)).")
        }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String) throws {
        var q = query
        let key = kSecValueData as String
        let data = Data(token.utf8)
        q[key] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        var s = SecItemAdd(q as CFDictionary,nil)
        if s == errSecDuplicateItem {
            s = SecItemUpdate(query as CFDictionary, [key:data] as CFDictionary)
        }
        if s != errSecSuccess { throw Problem("Login kunne ikke gemmes i Nøglering (\(s)).") }
    }
    static func remove() throws {
        let s = SecItemDelete(query as CFDictionary)
        if s != errSecSuccess && s != errSecItemNotFound { throw Problem("Kunne ikke slette login (\(s)).") }
    }
}

struct Device: Decodable { let device_code, user_code: String; let expires_in, interval: Int }
struct Grant: Decodable { let access_token, error: String?; let interval: Int? }
struct Account: Decodable { let login: String }
struct Repository: Decodable { let full_name: String }
struct Runner: Decodable, Identifiable {
    let id: Int
    let name, status: String
    let busy: Bool
    var online: Bool { status == "online" }
}
struct Fleet: Decodable { let runners: [Runner] }
struct Pull: Decodable, Identifiable {
    struct Head: Decodable { let sha: String }
    let number: Int
    let title, html_url: String
    let draft: Bool?
    let head: Head
    let merged_at: Date?
    var id: Int { number }
}
struct Run: Decodable, Identifiable {
    let id: Int
    let name: String?
    let html_url, status: String
    let conclusion, head_branch: String?
    let updated_at: Date
    var active: Bool { status != "completed" }
    var failed: Bool { ["failure","timed_out","action_required"].contains(conclusion ?? "") }
}
struct Runs: Decodable { let workflow_runs: [Run] }
struct Job: Decodable, Identifiable {
    let id: Int
    let name, html_url, status: String
    let runner_name, conclusion: String?
    let started_at, completed_at: Date?
    var seconds: Int? {
        guard let start = started_at else { return nil }
        return max(0,Int((completed_at ?? Date()).timeIntervalSince(start)))
    }
}
struct Jobs: Decodable { let jobs: [Job] }
struct MergeResult: Decodable { let merged: Bool }
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
struct GitHub {
    let token: String
    static let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    static func decode<T:Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self,from:data)
    }
    static func makeRequest(_ address: String, token: String = "", method: String = "GET",
                        body: [String:String]? = nil) throws -> URLRequest {
        guard let url = URL(string: address), url.scheme == "https",
              url.host == (token.isEmpty ? "github.com" : "api.github.com") else { throw Problem("Ugyldig adresse.") }
        var req = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        req.httpMethod = method
        req.setValue("GitPulse/1.1",forHTTPHeaderField:"User-Agent")
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        if !token.isEmpty { req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        if let body, token.isEmpty {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
            func encode(_ text:String) -> String {
                text.addingPercentEncoding(withAllowedCharacters:allowed) ?? ""
            }
            let form = body.sorted { $0.key < $1.key }.map { encode($0.key)+"="+encode($0.value) }.joined(separator:"&")
            req.httpBody = Data(form.utf8)
            req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        } else if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        }
        return req
    }
    static func request(_ address: String, token: String = "", method: String = "GET",
                        body: [String:String]? = nil) async throws -> Data {
        let req = try makeRequest(address,token:token,method:method,body:body)
        let (data,response) = try await session.data(for:req)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw Problem("GitHub svarede ikke.") }
        return try checked(data,http,oauth:token.isEmpty)
    }
    static func checked(_ data:Data, _ http:HTTPURLResponse, oauth:Bool) throws -> Data {
        if oauth && (200...499).contains(http.statusCode) && http.statusCode != 429 {
            let reply:Grant? = try? decode(data)
            if let reason = reply?.error {
                switch reason {
                case "authorization_pending","slow_down":
                    guard http.url?.path == "/login/oauth/access_token",
                          http.statusCode == 200 || http.statusCode == 400,
                          reply?.access_token == nil else { throw Problem("Uventet svar fra GitHub under login.") }
                    return data
                case "device_flow_disabled": throw Problem("Aktivér Enable Device Flow i din OAuth-app på GitHub, og gem ændringen.")
                case "incorrect_client_credentials","invalid_client": throw Problem("GitHub genkender ikke Client ID. Kopiér det fra din OAuth-app.")
                case "access_denied": throw Problem("Du afviste login på GitHub.")
                case "expired_token","incorrect_device_code": throw Problem("Engangskoden er udløbet eller ugyldig. Start login igen.")
                default: throw Problem("GitHub afviste login. Kontrollér din OAuth-app og Device Flow.")
                }
            }
            if http.statusCode == 400 {
                throw Problem(http.url?.path == "/login/device/code" ?
                    "GitHub afviste anmodningen om en kode (400). Kontrollér Client ID og Enable Device Flow." :
                    "GitHub afviste kodebekræftelsen (400). Start login igen.")
            }
        }
        switch http.statusCode {
        case 200...299: return data
        case 401: throw Problem("Login er udløbet. Log ud og ind igen.")
        case 403,429:
            if http.value(forHTTPHeaderField:"X-RateLimit-Remaining") == "0" || http.statusCode == 429 {
                throw Problem("GitHubs API-grænse er nået. Prøv senere.")
            }
            throw Problem("GitHub afviste adgang (403). Kontrollér rettigheder.")
        case 405,409,422: throw Problem("Handlingen blev afvist. Kontrollér status og regler på GitHub.")
        default: throw Problem("GitHub returnerede HTTP \(http.statusCode). Kontrollér adgang og indstillinger.")
        }
    }
    static func start(_ client: String) async throws -> Device {
        let data = try await request("https://github.com/login/device/code",method:"POST",
                                     body:["client_id":client,"scope":"repo"])
        guard let device: Device = try? decode(data) else { throw Problem("Kontrollér Client ID og Enable Device Flow på GitHub.") }
        return device
    }
    static func wait(_ client: String, _ d: Device) async throws -> String {
        var delay = max(5,d.interval)
        let until = Date().addingTimeInterval(Double(d.expires_in))
        while Date() < until {
            try await Task.sleep(nanoseconds: UInt64(delay)*1_000_000_000)
            let g: Grant = try decode(await request("https://github.com/login/oauth/access_token",method:"POST",
                body:["client_id":client,"device_code":d.device_code,"grant_type":"urn:ietf:params:oauth:grant-type:device_code"]))
            if let value = g.access_token, !value.isEmpty { return value }
            switch g.error {
            case "authorization_pending": continue
            case "slow_down": delay = max(delay+5,g.interval ?? 0)
            case "access_denied": throw Problem("Login blev afvist.")
            default: throw Problem("Koden er udløbet eller ugyldig. Prøv igen.")
            }
        }
        throw Problem("Koden er udløbet.")
    }
    func get<T:Decodable>(_ path: String) async throws -> T {
        try Self.decode(await Self.request("https://api.github.com"+path,token:token))
    }
    func repositories() async throws -> [String] {
        var names = Set<String>()
        var page = 1
        while true {
            let list: [Repository] = try await get("/user/repos?per_page=100&sort=full_name&page=\(page)")
            names.formUnion(list.map(\.full_name))
            if list.count < 100 { return names.sorted() }
            page += 1
        }
    }
    func merge(_ repo:String, _ pull:Pull) async throws {
        let result: MergeResult = try Self.decode(await Self.request("https://api.github.com/repos/\(repo)/pulls/\(pull.number)/merge",
            token:token,method:"PUT",body:["sha":pull.head.sha]))
        if !result.merged { throw Problem("PR kunne ikke flettes.") }
    }
    func retry(_ repo:String, _ run:Run) async throws {
        _ = try await Self.request("https://api.github.com/repos/\(repo)/actions/runs/\(run.id)/rerun-failed-jobs",token:token,method:"POST")
    }
}
