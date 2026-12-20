import AppKit
import Foundation

/// Proves the two capture boundaries by running them, not by reading the code:
///   1. nothing is captured while no task is running (including at launch),
///   2. a past day's folder is gone after launch, before anything can be captured.
/// Run with `--capture-boundary-test`; exits 0 only when both hold.
@MainActor
enum CaptureBoundaryTest {
    static func run() -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)
        var failures = 0
        let fm = FileManager.default

        let agent = CaptureAgent()
        let root = agent.root
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        // a folder from a previous day, with a shot in it
        let stale = root.appendingPathComponent("2020-01-01", isDirectory: true)
        try? fm.createDirectory(at: stale, withIntermediateDirectories: true)
        try? Data(repeating: 1, count: 8192).write(to: stale.appendingPathComponent("090000.png"))

        // launch path, with no running task
        agent.prepare()

        if fm.fileExists(atPath: stale.path) {
            print("FAIL past-day folder still present after launch purge: \(stale.lastPathComponent)")
            failures += 1
        } else {
            print("PASS past-day folder purged at launch")
        }

        // a tick while no task runs must not take a screenshot
        let before = pngCount(under: root)
        agent.tick()
        let after = pngCount(under: root)
        if after != before {
            print("FAIL a capture happened with no running task (before \(before), after \(after))")
            failures += 1
        } else {
            print("PASS no capture with no running task (png files under temp: \(after))")
        }

        // nothing may be written outside today's folder either
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let keep = CaptureAgent.dayKey()
        let strays = dirs.filter { $0.lastPathComponent != keep }
        if strays.isEmpty {
            print("PASS only today's folder exists under temp")
        } else {
            print("FAIL stray folders: \(strays.map { $0.lastPathComponent })")
            failures += 1
        }

        // what the non-capturing permission check reports on this machine
        print("INFO CGPreflightScreenCaptureAccess=\(CGPreflightScreenCaptureAccess()) needsPermission=\(agent.needsPermission)")

        print(failures == 0 ? "RESULT PASS" : "RESULT FAIL (\(failures))")
        return failures == 0 ? 0 : 1
    }

    private static func pngCount(under dir: URL) -> Int {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil) else { return 0 }
        var count = 0
        for case let url as URL in e where url.pathExtension.lowercased() == "png" { count += 1 }
        return count
    }
}
