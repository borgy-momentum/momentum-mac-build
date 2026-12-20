import AppKit
import Foundation
import SwiftUI

struct Shot: Identifiable, Hashable {
    let id: String
    let url: URL
    let time: String
}

/// What the card can honestly say about capturing right now.
enum CaptureState {
    case off      // he switched it off for this task
    case on       // switched on and allowed: a shot really lands every 30 minutes
    case blocked  // switched on, but macOS has not given Screen Recording
}

/// Takes a screenshot every 30 minutes, but only while a task is running, and
/// only keeps today's folder. Everything stays in the system temp directory.
///
/// The timer belongs to the app, not to a screen: it starts at launch and keeps
/// running whichever tab is open, with the window behind another app, and with
/// the window closed. A capture is only ever claimed when a real file lands.
@MainActor
final class CaptureAgent: ObservableObject {
    static let shared = CaptureAgent()

    @Published private(set) var shots: [Shot] = []
    /// True when macOS has not allowed Screen Recording. The app must never say
    /// "Captures on" while this is true.
    @Published var needsPermission = false
    @Published private(set) var lastError: String?
    @Published private(set) var running = false
    @Published private(set) var lastShotAt: Date?

    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var lastShot: Date?
    private var lastFailure: Date?
    private var observers: [NSObjectProtocol] = []

    /// How often a shot is taken while a task runs. The self-test shortens it.
    private(set) var interval: TimeInterval = 30 * 60
    /// After a failed attempt, wait this long before trying again, so a refused
    /// capture is retried (a grant can appear) without hammering the system.
    private let retryAfterFailure: TimeInterval = 60

    /// The self-test swaps in a grab that writes a real file on a machine with no
    /// Screen Recording grant. Production never sets this.
    var grabOverride: ((URL) -> URL?)?

    /// macOS runs a quarantined app from a random read-only path; a grant given
    /// to that copy is gone at the next launch.
    var bundlePath: String { Bundle.main.bundleURL.path }
    var isTranslocated: Bool { bundlePath.contains("AppTranslocation") }
    var inApplications: Bool { bundlePath.hasPrefix("/Applications/") }

    var locationNote: String? {
        if isTranslocated {
            return "macOS is running Momentum from a temporary copy, so Screen Recording can never stick. Move it into Applications and open it from there."
        }
        if !inApplications {
            return "Momentum is not running from Applications. Move it into Applications, open it from there, then allow Screen Recording."
        }
        return nil
    }

    var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("momentum-shots", isDirectory: true)
    }
    var todayDir: URL {
        root.appendingPathComponent(Self.dayKey(), isDirectory: true)
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Started once, at launch, before any screen exists. Idempotent: calling it
    /// again (the self-test does, with a short interval) replaces the timer.
    func start(interval: TimeInterval = 30 * 60) {
        AppLog.write("CaptureAgent.start interval=\(Int(interval))")
        self.interval = interval
        prepare()
        observeLifecycle()
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // .common, so a drag, a menu or a resize never stalls the capture clock.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refreshList()
        // A task may already be running when the app opens; do not make it wait.
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        endActivity()
    }

    /// Reads the permission without taking a screenshot: a probe capture would
    /// photograph the desktop outside a work session, which must not happen.
    func prepare() {
        purgePastDays()
        needsPermission = !CGPreflightScreenCaptureAccess()
        if !needsPermission { lastError = nil }
    }

    private func observeLifecycle() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.prepare()
                    // After sleep or a return to the app, a capture may be overdue.
                    self?.tick()
                }
            })
        }
    }

    /// A real grab decides whether capture works, never the permission flag.
    /// The app grabs the screen itself first, because that uses the grant the app
    /// holds; the command-line tool is only a fallback for the rare machine where
    /// the in-process grab returns nothing.
    @discardableResult
    func grab(into dir: URL) -> URL? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "HHmmss"
        let file = dir.appendingPathComponent("\(f.string(from: Date())).png")

        if let image = grabInProcess() {
            let rep = NSBitmapImageRep(cgImage: image)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: file)
                if let ok = sized(file) { return ok }
            }
        }
        return grabWithTool(into: dir)
    }

    /// The screen as this app sees it. No permission means no image, which is
    /// exactly why the permission is checked before a grab is attempted.
    private func grabInProcess() -> CGImage? {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        guard !bounds.isEmpty else { return nil }
        return CGWindowListCreateImage(bounds, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution])
    }

    private func grabWithTool(into dir: URL) -> URL? {
        let f = DateFormatter()
        f.dateFormat = "HHmmss"
        let file = dir.appendingPathComponent("\(f.string(from: Date())).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-t", "png", file.path]
        do { try p.run(); p.waitUntilExit() } catch { return nil }
        return sized(file)
    }

    /// A file that is too small is a refusal, not a screenshot.
    private func sized(_ file: URL) -> URL? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attrs?[.size] as? Int) ?? 0
        guard size > 5000 else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return file
    }

    /// Asks macOS for Screen Recording the first time a task with captures on
    /// starts and the grant is missing. Without this the system prompt never
    /// appears, and a capture would fail for reasons he could not see.
    private var askedThisRun = false
    /// The self-test turns this off: no one is at the machine to answer the
    /// system dialog, so asking would only hang the run.
    var suppressPermissionPrompt = false

    func requestPermissionIfNeeded() {
        guard !askedThisRun, !CGPreflightScreenCaptureAccess() else { return }
        askedThisRun = true
        guard !suppressPermissionPrompt else { return }
        // Off the main thread: the system dialog stays up until he answers it.
        Task.detached { [weak self] in
            _ = CGRequestScreenCaptureAccess()
            await MainActor.run { self?.prepare() }
        }
    }

    /// Called on every state refresh, so it has to be cheap when nothing changed.
    func setRunning(_ isRunning: Bool) {
        guard running != isRunning else { return }
        running = isRunning
        if isRunning {
            beginActivity()
            requestPermissionIfNeeded()
            tick()   // first shot straight away, not up to five seconds later
        } else {
            lastShot = nil
            lastFailure = nil
            endActivity()
        }
    }

    func tick() {
        purgePastDays()
        guard running else { endActivity(); return }
        beginActivity()

        // The self-test's stand-in grab is the only thing allowed past a missing
        // grant: production never captures without the permission.
        if grabOverride == nil {
            guard CGPreflightScreenCaptureAccess() else {
                needsPermission = true
                lastError = "Screen Recording is off, so nothing is being saved."
                return
            }
            needsPermission = false
        }

        if let last = lastShot, Date().timeIntervalSince(last) < interval { return }
        if let failed = lastFailure, Date().timeIntervalSince(failed) < retryAfterFailure { return }

        // A password field, a bank page or a card is never photographed at all.
        let front = NSWorkspace.shared.frontmostApplication
        if let why = FocusChecker.sensitiveReason(frontApp: front?.localizedName,
                                                   windowTitle: front.flatMap { FocusChecker.windowTitle(for: $0.processIdentifier) }) {
            lastError = "Skipped this capture: the screen showed \(why), which is never captured."
            lastShot = Date()      // do not retry straight away, and do not count it as a gap
            return
        }

        let dir = todayDir
        AppLog.write("capture: grabbing")
        if let file = grabOverride?(dir) ?? grab(into: dir) {
            lastShot = Date()
            lastShotAt = lastShot
            lastFailure = nil
            lastError = nil
            refreshList()
            Task { await FocusChecker.shared.check(shotAt: file, task: Store.shared.runningTask) }
        } else {
            lastFailure = Date()
            needsPermission = !CGPreflightScreenCaptureAccess()
            lastError = "A capture was due but macOS refused it. Allow Screen Recording again, then quit and reopen Momentum."
        }
    }

    /// Reads the permission the agent already refreshed (every tick, and on wake
    /// or activation), so drawing the card never talks to the system itself.
    func state(for task: TaskItem) -> CaptureState {
        if (task.capture ?? 1) == 0 { return .off }
        return needsPermission ? .blocked : .on
    }

    /// When the next shot is due, for the screenshots page to say out loud.
    var nextDue: Date? {
        guard running, !needsPermission else { return nil }
        guard let lastShot else { return Date() }
        return lastShot.addingTimeInterval(interval)
    }

    func refreshList() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: todayDir, includingPropertiesForKeys: nil)) ?? []
        shots = files
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                let time = name.count >= 4 ? "\(name.prefix(2)):\(name.dropFirst(2).prefix(2))" : name
                return Shot(id: name, url: url, time: time)
            }
    }

    /// Deletes every folder that is not today's. Called on launch, on resume,
    /// and before every capture, so a capture can never land next to yesterday's.
    func purgePastDays() {
        let fm = FileManager.default
        let keep = Self.dayKey()
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for d in dirs where d.lastPathComponent != keep {
            try? fm.removeItem(at: d)
        }
    }

    /// Keeps App Nap from parking the app while a task runs, so the half-hour
    /// capture still happens with the window behind everything else.
    private func beginActivity() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.background, .automaticTerminationDisabled],
            reason: "A task is running, so a screenshot is taken every 30 minutes")
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Clears a stale Screen Recording entry for this bundle id and reopens the
    /// app, so macOS asks once, cleanly, for the build that is installed.
    func resetPermission() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ScreenCapture", Bundle.main.bundleIdentifier ?? "com.borgy.momentum.mac"]
        try? p.run()
        p.waitUntilExit()
        relaunch()
    }

    /// macOS only applies a new Screen Recording grant after a relaunch.
    func relaunch() {
        let url = Bundle.main.bundleURL
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", url.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
