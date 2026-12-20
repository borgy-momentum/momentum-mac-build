import AppKit
import Foundation
import UserNotifications

/// Watches what is in front while a task runs. Uses a local vision model when
/// one is installed, otherwise the frontmost app. Never leaves the machine.
@MainActor
final class FocusChecker: ObservableObject {
    static let shared = FocusChecker()

    @Published var enabled = true
    @Published var useVision = true
    @Published private(set) var model: String?

    private var lastAlert: (what: String, when: Date)?
    private let quietFor: TimeInterval = 20 * 60

    private let distractions = [
        "youtube", "netflix", "twitter", "instagram", "tiktok", "reddit",
        "discord", "whatsapp", "telegram", "messages", "steam", "twitch",
        "prime video", "facebook", "spotify"
    ]

    init() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        model = Self.localModel()
        if model == nil { useVision = false }
    }

    func check(shotAt file: URL) async {
        guard enabled else { return }
        guard let task = await MainActor.run(body: { Store.shared.runningTaskTitle }) else { return }
        if useVision, let model, let verdict = await askVision(model: model, file: file, task: task) {
            if !verdict { alert(what: "the screen", task: task) }
            return
        }
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        guard !app.isEmpty else { return }
        let lower = app.lowercased()
        if distractions.contains(where: { lower.contains($0) }) {
            alert(what: app, task: task)
        }
    }

    private func alert(what: String, task: String) {
        if let last = lastAlert, last.what == what, Date().timeIntervalSince(last.when) < quietFor { return }
        lastAlert = (what, Date())
        let content = UNMutableNotificationContent()
        content.title = "Focus"
        content.body = "You're on \(what), the task is \(task)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func localModel() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["ollama", "list"]
        let pipe = Pipe()
        p.standardOutput = pipe
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard let data = try? pipe.fileHandleForReading.readToEnd(), let text = String(data: data, encoding: .utf8)?.lowercased() else { return nil }
        for name in ["moondream", "qwen2.5-vl", "qwen2.5vl", "qwen3-vl", "llava"] where text.contains(name) {
            return name
        }
        return nil
    }

    private func askVision(model: String, file: URL, task: String) async -> Bool? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let b64 = data.base64EncodedString()
        var req = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "prompt": "This is a screenshot taken while working on the task: \(task). Does the screen clearly show that work? Answer yes or no only.",
            "images": [b64],
            "stream": false,
            "options": ["temperature": 0]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = payload
        guard let (respData, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let answer = (obj["response"] as? String)?.lowercased() else { return nil }
        if answer.hasPrefix("yes") { return true }
        if answer.hasPrefix("no") { return false }
        return nil
    }
}
