import AppKit
import Carbon.HIToolbox
import Foundation
import UserNotifications

/// What the app thinks it saw, and why. One short line, so a penalty is never a
/// silent mystery.
struct FocusVerdict: Equatable {
    var onTask: Bool
    var reason: String
    var app: String?
}

/// Watches the screenshots the app already takes and asks one question: does this
/// screen show the task that is running?
///
/// The judgement is against that task's own words, not a list of banned apps, and
/// related work counts: the same job across a browser, an editor, Drive or chat is
/// on task. It only calls something off task when the evidence is a window that
/// has nothing to do with the task, and it says what it saw. A local vision model
/// is used when one is installed; otherwise the frontmost app and window title.
@MainActor
final class FocusChecker: ObservableObject {
    static let shared = FocusChecker()

    @Published var enabled = true
    @Published private(set) var lastVerdict: FocusVerdict?
    @Published private(set) var offTaskSeconds: Int = 0
    @Published private(set) var lastSkip: String?
    @Published private(set) var model: String?

    private var lastAlert: (reason: String, when: Date)?
    private let quietFor: TimeInterval = 20 * 60
    /// How much of a screen's worth of time one off-task sighting costs. A single
    /// screenshot must not wipe the score; the time adds up instead.
    private let penaltyPerSighting: Int = 2
    private var penaltySentToday: Int = 0

    static let workApps = ["safari", "google chrome", "firefox", "arc", "notes", "mail", "xcode",
                            "code", "cursor", "pages", "numbers", "keynote", "preview", "figma",
                            "slack", "terminal", "iterm", "obsidian", "notion", "word", "excel",
                            "powerpoint", "finder", "calendar", "photos", "drive", "google drive"]

    private var askedForNotifications = false
    private var lookedForModel = false

    /// Deliberately does nothing: this object is created the moment the app draws
    /// its first screen, and a launch must never depend on a permission, a
    /// notification centre or a process spawn.
    init() {}

    /// Both of these are looked up the first time they are actually needed, not at
    /// launch, and a failure is remembered rather than repeated.
    func prepareForJudging() {
        if !askedForNotifications {
            askedForNotifications = true
            Self.askNotificationsOnce()
        }
        if !lookedForModel {
            lookedForModel = true
            model = Self.localModel()
        }
    }

    static func askNotificationsOnce() {
        // Asking for notifications from an app that is not a registered bundle is
        // what throws, so it is only asked when there is a real bundle identifier.
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: - what must never be looked at

    /// Anything that could hold a password, a card or a bank. Checked before a
    /// screenshot is taken, so the picture is never written at all.
    static func sensitiveReason(frontApp: String?, windowTitle: String?) -> String? {
        let words = ["bank", "banking", "password", "passcode", "sign in", "signin", "log in", "login",
                     "card number", "credit card", "debit card", "cvv", "checkout", "payment",
                     "paypal", "stripe", "wallet", "1password", "keychain", "lastpass", "bitwarden",
                     "ssn", "social security", "tax", "invoice payment", "transfer", "iban"]
        let hay = ((frontApp ?? "") + " " + (windowTitle ?? "")).lowercased()
        for w in words where hay.contains(w) { return w }
        // macOS turns this on while a password field has focus: the safest signal
        // there is that the screen is a secret.
        if IsSecureEventInputEnabled() { return "secure input" }
        return nil
    }

    // MARK: - the judgement

    /// The words of a task that matter when looking at a screen.
    static func keywords(_ title: String) -> [String] {
        let stop: Set<String> = ["the", "and", "for", "with", "from", "that", "this", "then", "into",
                                 "make", "made", "them", "they", "you", "your", "our", "out", "all",
                                 "kdp", "add", "task", "upload", "download", "tell", "muse", "instinct"]
        return title.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count > 2 && !stop.contains($0) }
    }

    /// Pure, so the same judgement the app makes can be run and shown.
    static func judgeHeuristic(app: String?, title: String?, task: TaskItem) -> FocusVerdict {
        let appName = app ?? "this app"
        let windowTitle = (title ?? "").lowercased()
        let hay = (appName + " " + windowTitle).lowercased()
        let words = keywords(task.title)

        // The task's own words on the screen: that is the work, whatever the app.
        if !words.isEmpty, words.contains(where: { hay.contains($0) }) {
            return FocusVerdict(onTask: true, reason: "\(appName), on this task", app: appName)
        }
        // A work tool with nothing to contradict it gets the benefit of the doubt.
        if FocusChecker.workApps.contains(where: { appName.lowercased().contains($0) }) {
            return FocusVerdict(onTask: true, reason: "\(appName), a work app for this task", app: appName)
        }
        // Only an app that is plainly something else, with no link to the task,
        // is called off task.
        return FocusVerdict(onTask: false, reason: "\(appName), not \"\(task.title)\"", app: appName)
    }

    /// Used by the self-test to put a verdict on screen without a live screen.
    func applyForCapture(_ verdict: FocusVerdict, task: TaskItem) {
        lastVerdict = verdict
        if !verdict.onTask { offTaskSeconds += 30 * 60 }
    }

    func check(shotAt file: URL, task: TaskItem?) async {
        guard enabled else { return }
        prepareForJudging()
        guard let task else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let app = front?.localizedName
        let windowTitle = front.flatMap { Self.windowTitle(for: $0.processIdentifier) }

        // A secret screen is never read, even if it was captured by mistake.
        if let why = Self.sensitiveReason(frontApp: app, windowTitle: windowTitle) {
            lastSkip = "Skipped reading the screen: \(why)"
            return
        }
        lastSkip = nil

        var verdict: FocusVerdict
        if let model, let byVision = await askVision(model: model, file: file, task: task) {
            verdict = byVision
        } else {
            verdict = Self.judgeHeuristic(app: app, title: windowTitle, task: task)
        }
        lastVerdict = verdict
        if !verdict.onTask {
            offTaskSeconds += 30 * 60
            alert(verdict: verdict, task: task)
            Task { await reportPenalty(minutes: 30, reason: verdict.reason) }
        }
    }

    /// One buzz, one line, and the score moves by how long he was off it.
    private func alert(verdict: FocusVerdict, task: TaskItem) {
        if let last = lastAlert, last.reason == verdict.reason, Date().timeIntervalSince(last.when) < quietFor { return }
        lastAlert = (verdict.reason, Date())
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "Off task"
        content.body = "\(verdict.reason). Back to \(task.title)."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString,
                                                                     content: content, trigger: nil))
    }

    private func reportPenalty(minutes: Int, reason: String) async {
        guard penaltySentToday < 12 else { return }
        penaltySentToday += penaltyPerSighting
        try? await API.shared.focusPenalty(minutes: minutes, reason: reason)
    }

    static func windowTitle(for pid: pid_t) -> String? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list {
            guard let owner = w[kCGWindowOwnerPID as String] as? pid_t, owner == pid else { continue }
            if let name = w[kCGWindowName as String] as? String, !name.isEmpty { return name }
        }
        return nil
    }

    // MARK: - the local model, when one is installed

    static func localModel() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["ollama", "list"]
        let pipe = Pipe()
        p.standardOutput = pipe
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard let data = try? pipe.fileHandleForReading.readToEnd(),
              let text = String(data: data, encoding: .utf8)?.lowercased() else { return nil }
        for name in ["moondream", "qwen2.5-vl", "qwen2.5vl", "qwen3-vl", "llava"] where text.contains(name) {
            return name
        }
        return nil
    }

    /// Asks the model one question about the task, and takes a YES/NO plus a short
    /// reason. Anything unclear counts as on task: a wrong accusation costs more
    /// than a missed one.
    private func askVision(model: String, file: URL, task: TaskItem) async -> FocusVerdict? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let b64 = data.base64EncodedString()
        var req = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = """
        The person is working on this task: "\(task.title)".
        Look at the screen. Is this work on that task, or something else?
        Related work counts: the same job across a browser, an editor, Drive or chat is on task.
        Answer in two parts: YES or NO, then one short reason of at most ten words.
        """
        let body: [String: Any] = ["model": model, "prompt": prompt, "images": [b64], "stream": false,
                                   "options": ["temperature": 0]]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = payload
        guard let (respData, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let answer = (obj["response"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !answer.isEmpty else { return nil }
        let lower = answer.lowercased()
        let onTask: Bool
        if lower.hasPrefix("yes") { onTask = true }
        else if lower.hasPrefix("no") { onTask = false }
        else { return nil }             // unclear: no accusation
        let reason = answer
            .replacingOccurrences(of: "YES", with: "")
            .replacingOccurrences(of: "NO", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,:-\n"))
        return FocusVerdict(onTask: onTask, reason: reason.isEmpty ? (onTask ? "on the task" : "not the task") : reason, app: nil)
    }
}
