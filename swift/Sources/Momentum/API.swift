import Foundation

enum APIError: LocalizedError {
    case server(Int, String)
    case notSignedIn
    var errorDescription: String? {
        switch self {
        case let .server(code, body): return body.isEmpty ? "Server said \(code)" : body
        case .notSignedIn: return "Not signed in"
        }
    }
}

/// Talks to the same Worker the web and phone apps use.
final class API {
    static let shared = API()
    let base = URL(string: "https://momentum.whatifyday.workers.dev")!

    private var session: URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg)
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        try await send(base.appendingPathComponent(path), method: method, body: body)
    }

    private func send(_ url: URL, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.server(0, "") }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            // The worker answers {"error":"..."}; show that sentence, not the JSON.
            var message = text
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? String, !err.isEmpty {
                message = err.prefix(1).uppercased() + err.dropFirst()
            }
            throw APIError.server(http.statusCode, message)
        }
        return data
    }

    func login(email: String, password: String) async throws {
        _ = try await request("/api/auth/login", method: "POST", body: ["email": email, "password": password])
    }

    func state() async throws -> AppState {
        let data = try await request("/api/state")
        return try JSONDecoder().decode(AppState.self, from: data)
    }

    func start(_ id: String) async throws { _ = try await request("/api/tasks/\(id)/start", method: "POST") }
    func finish(_ id: String, minutes: Int?, outcome: String? = nil) async throws -> FinishResult {
        var b: [String: Any] = [:]
        if let minutes { b["minutes"] = minutes }
        if let outcome, !outcome.isEmpty { b["outcome"] = outcome }
        let data = try await request("/api/tasks/\(id)/finish", method: "POST", body: b)
        return try JSONDecoder().decode(FinishResult.self, from: data)
    }
    func setCapture(_ id: String, _ on: Bool) async throws {
        _ = try await request("/api/tasks/\(id)", method: "PATCH", body: ["capture": on])
    }

    // ---- week blocks ----
    struct WeekResponse: Codable { var week: Week }

    func createBlock(_ body: [String: Any]) async throws -> Week {
        let data = try await request("/api/plan", method: "POST", body: body)
        return try JSONDecoder().decode(WeekResponse.self, from: data).week
    }

    func updateBlock(_ id: String, _ body: [String: Any]) async throws -> Week {
        let data = try await request("/api/plan/\(id)", method: "PATCH", body: body)
        return try JSONDecoder().decode(WeekResponse.self, from: data).week
    }

    func deleteBlock(_ id: String, scope: String) async throws -> Week {
        var comps = URLComponents(url: base.appendingPathComponent("/api/plan/\(id)"), resolvingAgainstBaseURL: false)
        if scope == "series" { comps?.queryItems = [URLQueryItem(name: "scope", value: "series")] }
        guard let url = comps?.url else { throw APIError.server(0, "bad url") }
        let data = try await send(url, method: "DELETE")
        return try JSONDecoder().decode(WeekResponse.self, from: data).week
    }

    /// Starting a block starts the work itself: the worker makes one task for it
    /// and links the two, so the timer, the log and the week agree.
    struct BlockStartResponse: Codable {
        var task: TaskItem
        var tasks: [TaskItem]
        var stats: Stats
        var week: Week
        var log: [LogEntry]
    }

    func startBlock(_ id: String) async throws -> BlockStartResponse {
        let data = try await request("/api/plan/\(id)/start", method: "POST", body: [:])
        return try JSONDecoder().decode(BlockStartResponse.self, from: data)
    }

    func setState(_ id: String, _ state: String) async throws {
        _ = try await request("/api/tasks/\(id)", method: "PATCH", body: ["state": state])
    }

    /// The score moves when the screen shows something else for a while. The
    /// server decides how much, so one screenshot can never wipe it.
    func focusPenalty(minutes: Int, reason: String) async throws {
        _ = try await request("/api/focus", method: "POST", body: ["minutes": minutes, "reason": reason])
    }

    /// Adding a task from the app itself, the same record the web writes.
    func createTask(title: String, projectId: String?, dueAt: Date?, estimateMinutes: Int? = nil) async throws -> TaskItem {
        var b: [String: Any] = ["title": title]
        if let projectId { b["project_id"] = projectId }
        if let estimateMinutes { b["estimate_minutes"] = estimateMinutes }
        if let dueAt {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            b["due_at"] = f.string(from: dueAt)
        }
        let data = try await request("/api/tasks", method: "POST", body: b)
        struct Response: Decodable { let task: TaskItem }
        return try JSONDecoder().decode(Response.self, from: data).task
    }

    /// What "Fix my day" would do, computed by the server without writing anything.
    func planFix() async throws -> FixPlan {
        let data = try await request("/api/day/fix", method: "POST", body: [:])
        return try JSONDecoder().decode(FixPlan.self, from: data)
    }

    /// Committing exactly the moves he was shown. Returns how many landed.
    func applyFix(moves: [FixMove]) async throws -> Int {
        let payload: [[String: Any]] = moves.map { m in
            var d: [String: Any] = ["title": m.title, "day": m.day,
                                    "start_time": m.start_time, "end_time": m.end_time,
                                    "minutes": m.minutes ?? 0]
            if let id = m.task_id { d["task_id"] = id }
            if let pid = m.project_id { d["project_id"] = pid }
            return d
        }
        let data = try await request("/api/day/fix", method: "POST", body: ["apply": true, "moves": payload])
        struct Response: Decodable { let applied: Int?; let refused: [String]? }
        let res = try JSONDecoder().decode(Response.self, from: data)
        return res.applied ?? 0
    }

    /// The category is a real project of his, or nothing at all. The server
    /// refuses an id that is not his, so a task cannot drift into a fake category.
    func setProject(_ id: String, _ projectId: String?) async throws {
        _ = try await request("/api/tasks/\(id)", method: "PATCH", body: ["project_id": projectId ?? NSNull()])
    }
}

/// One request he typed into the app's Ask Instinct box.
struct CommandItem: Codable, Identifiable, Hashable {
    let id: String
    var text: String
    var status: String
    var result: String?
    var error: String?
    var created_at: String
}

private struct CommandsResponse: Decodable { let commands: [CommandItem] }
private struct CommandResponse: Decodable { let command: CommandItem }

extension API {
    func commands(limit: Int = 20) async throws -> [CommandItem] {
        let data = try await request("/api/commands?limit=\(limit)")
        return try JSONDecoder().decode(CommandsResponse.self, from: data).commands
    }

    func sendCommand(_ text: String, source: String = "mac") async throws -> CommandItem {
        let data = try await request("/api/commands", method: "POST", body: ["text": text, "source": source])
        return try JSONDecoder().decode(CommandResponse.self, from: data).command
    }

    func cancelCommand(_ id: String) async throws -> CommandItem {
        let data = try await request("/api/commands/\(id)/cancel", method: "POST", body: [:])
        return try JSONDecoder().decode(CommandResponse.self, from: data).command
    }
}
