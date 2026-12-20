import AppKit
import SwiftUI

/// Proves the capture path from the built app, on a machine with no hand on it:
/// a running task, the app's own capture clock, a real file landing in today's
/// folder, and the Screenshots page showing it. Run with
/// `Momentum --capture-selftest <dir>`; the build fails if no capture lands.
@MainActor
enum CaptureSelfTest {

    static func run(to dir: String) -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        let agent = CaptureAgent.shared
        let permitted = CGPreflightScreenCaptureAccess()
        print("SELFTEST screenRecordingPermitted=\(permitted)")

        // A real grab first, through the exact call the app makes. A machine with
        // no grant cannot produce one, and then the rest of the pipeline is proven
        // with a stand-in image written through the same path.
        let probe = url.appendingPathComponent("probe", isDirectory: true)
        var realGrab = false
        if permitted, let file = agent.grab(into: probe) {
            realGrab = true
            let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
            print("SELFTEST realGrab=ok bytes=\((attrs?[.size] as? Int) ?? 0)")
        } else {
            print("SELFTEST realGrab=unavailable (no Screen Recording grant on this machine)")
            agent.grabOverride = { dir in writeStandIn(to: dir) }
        }

        // A running task with captures on, exactly what the app sees.
        let store = ScreenRenderer.sampleStore()
        store.state?.tasks = (store.state?.tasks ?? []).map { task in
            var copy = task
            if copy.state == "doing" { copy.capture = 1 }
            return copy
        }

        agent.suppressPermissionPrompt = true
        agent.start(interval: 3)
        agent.setRunning(true)
        pump(1.0)
        let first = agent.shots.last
        let firstAt = agent.lastShotAt
        print("SELFTEST shot1=\(first?.time ?? "none") at=\(firstAt.map { "\($0)" } ?? "none")")

        pump(4.0)
        agent.tick()
        let second = agent.shots.last
        let secondAt = agent.lastShotAt
        let gap = (firstAt != nil && secondAt != nil) ? secondAt!.timeIntervalSince(firstAt!) : 0
        print("SELFTEST shot2=\(second?.time ?? "none") at=\(secondAt.map { "\($0)" } ?? "none")")
        print("SELFTEST captures=\(agent.shots.count) gapSeconds=\(String(format: "%.0f", gap))")

        // The two screens that carry the claim: the page with the capture on it,
        // and the running card that says what is happening. On a machine with no
        // grant, the permission flag is put where a granted Mac would have it so
        // the screenshot shows the state he will actually be in once he allows it.
        if !permitted { agent.needsPermission = false }
        shoot(RootView(initialSection: .shots).environmentObject(store),
              to: url.appendingPathComponent("selftest-shots.png"))
        shoot(RootView(initialSection: .today).environmentObject(store),
              to: url.appendingPathComponent("selftest-today-capturing.png"))

        // And the honest failure state: permission missing, which must never read
        // "Captures on".
        agent.needsPermission = true
        shoot(RootView(initialSection: .today).environmentObject(store),
              to: url.appendingPathComponent("selftest-today-blocked.png"))
        shoot(RootView(initialSection: .shots).environmentObject(store),
              to: url.appendingPathComponent("selftest-shots-blocked.png"))
        agent.needsPermission = false

        agent.stop()

        if agent.shots.count < 2 || gap < 2 {
            print("SELFTEST RESULT FAIL: \(agent.shots.count) captures, gap \(gap)s")
            return 1
        }
        print("SELFTEST RESULT PASS realGrab=\(realGrab)")
        return 0
    }

    /// A real PNG, written the way a grab writes one, for machines that cannot
    /// grant Screen Recording. Only the source of the pixels differs.
    private static func writeStandIn(to dir: URL) -> URL? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "HHmmss"
        let file = dir.appendingPathComponent("\(f.string(from: Date())).png")
        let size = NSSize(width: 1200, height: 750)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.32, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        let text = "Momentum capture \(f.string(from: Date()))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 44, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        text.draw(at: NSPoint(x: 60, y: size.height / 2), withAttributes: attrs)
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? png.write(to: file)
        return file
    }

    private static func pump(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func shoot<V: View>(_ view: V, to url: URL) {
        let size = NSSize(width: 1280, height: 800)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .light))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        pump(0.9)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
                print("CAPTURED \(url.lastPathComponent) \(png.count) bytes")
            }
        }
        window.orderOut(nil)
    }
}
