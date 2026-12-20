import AppKit
import Foundation
import SwiftUI

struct Shot: Identifiable, Hashable {
    let id: String
    let url: URL
    let time: String
}

/// Takes a screenshot every 30 minutes, but only while a task is running, and
/// only keeps today's folder. Everything stays in the system temp directory.
@MainActor
final class CaptureAgent: ObservableObject {
    static let shared = CaptureAgent()

    @Published private(set) var shots: [Shot] = []
    @Published private(set) var needsPermission = false
    @Published private(set) var lastError: String?

    private var timer: Timer?
    private var lastShot: Date?
    private var running = false
    private var observers: [NSObjectProtocol] = []
    private let interval: TimeInterval = 30 * 60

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

    func start() {
        prepare()
        observeWakeAndActivation()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        refreshList()
    }

    /// Runs on every launch and on resume, before anything can be captured:
    /// past-day folders are deleted, and the permission state is read without
    /// taking a screenshot (a probe capture would photograph the desktop
    /// outside a work session, which is exactly what must not happen).
    func prepare() {
        purgePastDays()
        needsPermission = !CGPreflightScreenCaptureAccess()
    }

    private func observeWakeAndActivation() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.prepare() }
            })
        }
    }

    /// A real grab decides whether capture works, never the permission flag.
    @discardableResult
    func grab(into dir: URL) -> URL? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "HHmmss"
        let file = dir.appendingPathComponent("\(f.string(from: Date())).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-t", "png", file.path]
        do { try p.run(); p.waitUntilExit() } catch { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attrs?[.size] as? Int) ?? 0
        guard size > 5000 else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return file
    }

    func setRunning(_ isRunning: Bool) {
        running = isRunning
        if !isRunning { lastShot = nil }
    }

    func tick() {
        purgePastDays()
        guard running else { return }
        if let last = lastShot, Date().timeIntervalSince(last) < interval { return }
        if let file = grab(into: todayDir) {
            lastShot = Date()
            needsPermission = false
            lastError = nil
            refreshList()
            Task { await FocusChecker.shared.check(shotAt: file) }
        } else {
            needsPermission = true
            lastError = "Screen Recording is off, so nothing is being saved."
        }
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
