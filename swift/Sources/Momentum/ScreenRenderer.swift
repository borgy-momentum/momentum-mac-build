import AppKit
import SwiftUI

/// Sample data for the captures, built around the moment the build runs so the
/// screens always show a block that is actually running.
enum Sample {
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone.current
        return f
    }()

    static var today: String { dayFormatter.string(from: Date()) }

    static func day(_ offset: Int) -> String {
        dayFormatter.string(from: Date().addingTimeInterval(Double(offset) * 86400))
    }

    static func clock(_ offsetMinutes: Int) -> String {
        timeFormatter.string(from: Date().addingTimeInterval(Double(offsetMinutes) * 60))
    }

    /// The week starts on Sunday, like the server's week_start.
    static var weekStart: String {
        let calendar = Calendar(identifier: .gregorian)
        var components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: Date())
        components.hour = 12
        let noon = calendar.date(from: components) ?? Date()
        let weekday = calendar.component(.weekday, from: noon)
        return dayFormatter.string(from: noon.addingTimeInterval(Double(1 - weekday) * 86400))
    }

    static var blocks: [PlanBlock] {
        [
            PlanBlock(id: "b1", day: today, project_id: "p1",
                      label: "Tell muse to make the KDP covers and merch mockups for next week",
                      start_time: clock(-30), end_time: clock(60), result: "planned",
                      note: nil, repeat_kind: "days", repeat_days: "0,2,4", series_id: "s1"),
            PlanBlock(id: "b2", day: today, project_id: "p2", label: "Download the daily merch file",
                      start_time: clock(90), end_time: clock(180), result: "planned",
                      note: nil, repeat_kind: "daily", repeat_days: nil, series_id: "s2"),
            PlanBlock(id: "b3", day: today, project_id: "p3", label: "Morning review",
                      start_time: clock(-240), end_time: clock(-210), result: "missed",
                      note: nil, repeat_kind: "once", repeat_days: nil, series_id: nil),
            PlanBlock(id: "b4", day: day(1), project_id: "p3", label: "Edit reel captions",
                      start_time: "10:00", end_time: "12:00", result: "planned",
                      note: nil, repeat_kind: "once", repeat_days: nil, series_id: nil),
            PlanBlock(id: "b5", day: day(2), project_id: "p1",
                      label: "Tell muse to make the KDP covers and merch mockups for next week",
                      start_time: clock(-30), end_time: clock(60), result: "planned",
                      note: nil, repeat_kind: "days", repeat_days: "0,2,4", series_id: "s1"),
            PlanBlock(id: "b6", day: day(4), project_id: "p1",
                      label: "Tell muse to make the KDP covers and merch mockups for next week",
                      start_time: clock(-30), end_time: clock(60), result: "planned",
                      note: nil, repeat_kind: "days", repeat_days: "0,2,4", series_id: "s1")
        ]
    }
}

/// Renders the app's screens to PNGs offscreen, so the layout can be looked at
/// on a machine with no display. Used by the build, not by the app.
@MainActor
enum ScreenRenderer {
    /// Data matching the web app's sample account, so a side-by-side comparison
    /// is comparing layout rather than different content.
    static func sampleStore() -> Store {
        let store = Store()
        store.signedIn = true
        store.state = AppState(
            user: User(id: "u1", email: "layoutcheck@momentum.local", name: "Muhammad", emoji: "🐺",
                       xp: 88, streak_days: 1, level: 1, xp_into_level: 88, xp_for_next: 300,
                       debt_blocks: 0, pledge_streak: 0),
            tasks: [
                TaskItem(id: "t1", title: "Write the launch email", state: "doing", project_id: "p1", notes: nil, minutes: nil, started_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-30)), ended_at: nil, due_at: nil, capture: nil),
                TaskItem(id: "t2", title: "Upload 3 KDP covers", state: "todo", project_id: "p1", notes: nil, minutes: nil, started_at: nil, ended_at: nil, due_at: nil, capture: nil),
                TaskItem(id: "t3", title: "Download the daily merch file", state: "todo", project_id: "p2", notes: nil, minutes: nil, started_at: nil, ended_at: nil, due_at: nil, capture: nil),
                TaskItem(id: "t4", title: "Edit the reel captions", state: "todo", project_id: "p3", notes: nil, minutes: nil, started_at: nil, ended_at: nil, due_at: nil, capture: nil),
                TaskItem(id: "t5", title: "Plan next week's blocks", state: "done", project_id: nil, notes: nil, minutes: 25, started_at: nil, ended_at: nil, due_at: nil, capture: nil),
                // No category at all: it has to stay visible under Everything and
                // must never show up under a category it does not belong to.
                TaskItem(id: "t6", title: "Sort the inbox", state: "todo", project_id: nil, notes: nil, minutes: nil, started_at: nil, ended_at: nil, due_at: nil, capture: nil)
            ],
            projects: [
                Project(id: "p1", name: "KDP", emoji: "📚", color: "#FF6B2C"),
                Project(id: "p2", name: "Merch", emoji: "👕", color: "#1F5BFF"),
                Project(id: "p3", name: "YouTube", emoji: "🎬", color: "#0E9F6E")
            ],
            log: [
                LogEntry(id: "l1", summary: "Plan next week's blocks", minutes: 25, created_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-600)))
            ],
            week: Week(week_start: Sample.weekStart, blocks: Sample.blocks, done_blocks: 0,
                        planned_blocks: Sample.blocks.count, missed_blocks: 1, done_tasks: 1,
                        done_minutes: 25, days_left: 7),
            stats: Stats(done_today: 1, minutes_today: 50, open_count: 4, doing_count: 1, today: Sample.today)
        )
        // Captures run on a live clock, same as the app: the stopwatch in the shots
        // is the real one, ticking.
        store.startClock()
        store.commands = [
            CommandItem(id: "c1", text: "fix my day", status: "done",
                        result: "Fixed your day: 4 tasks.\n- Write the launch email: today 10:00-10:45\n- Upload 3 KDP covers: today 10:45-11:30\n- Download the daily merch file: today 11:30-12:15",
                        error: nil, created_at: "2026-12-20T04:00:00Z"),
            CommandItem(id: "c2", text: "summarise my week and send it to Muse", status: "queued",
                        result: nil, error: nil, created_at: "2026-12-20T04:01:00Z")
        ]
        return store
    }

    /// Snapshot real SwiftUI views through AppKit. ImageRenderer returns its
    /// "cannot render" placeholder for anything that touches the window/view
    /// machinery, so each screen is hosted in an offscreen NSWindow instead.
    static func capture(to dir: String) {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let store = sampleStore()
        // Show the header's update pill in the captures: a newer build exists.
        BlockReminders.shared.startingNow = Sample.blocks.first
        UpdateCheck.shared.newer = BuildPointer(version: "2.0.99", build: 99, commit: "abc1234",
                                                url: "https://momentum.whatifyday.workers.dev/downloads/Momentum-native.dmg",
                                                published_at: "2026-12-20T10:00:00Z")

        for section in Section.allCases {
            let name = section.rawValue.lowercased()
            let view = RootView(initialSection: section)
                .environmentObject(store)
                .environment(\.colorScheme, .light)
                .frame(width: 1280, height: 800)
            snapshot(view, size: NSSize(width: 1280, height: 800),
                     to: url.appendingPathComponent("\(name)-1280.png"))
        }

        for (section, w, h) in [(Section.today, 1440.0, 900.0)] {
            let view = RootView(initialSection: section)
                .environmentObject(store)
                .environment(\.colorScheme, .light)
                .frame(width: w, height: h)
            snapshot(view, size: NSSize(width: w, height: h),
                     to: url.appendingPathComponent("\(section.rawValue.lowercased())-1440.png"))
        }

        // A tall Today, so the whole page shows: Up next with blocks, the missed
        // group and the finished list, not just what fits on a laptop screen.
        do {
            let height = 1500.0
            let view = RootView(initialSection: .today)
                .environmentObject(store)
                .environment(\.colorScheme, .light)
                .frame(width: 1280, height: height)
            snapshot(view, size: NSSize(width: 1280, height: height),
                     to: url.appendingPathComponent("today-tall.png"))
        }

        // the celebration and the finish sheet, on the sample account
        let celebration = Celebration(xp_gained: 88, xp_total: 333, level: 2, level_up: true,
                                      streak_days: 4, done_today: 3, first_of_day: false)
        let finishedTask = TaskItem(id: "t1", title: "Write the launch email", state: "done", project_id: "p1",
                                    notes: nil, minutes: 42, started_at: nil, ended_at: nil, due_at: nil, capture: 1)
        let celebrate = CelebrationView(celebration: celebration, task: finishedTask,
                                        project: "📚 KDP", onClose: {})
            .environmentObject(store)
            .environment(\.colorScheme, .light)
            .frame(width: 1280, height: 800)
        snapshot(celebrate, size: NSSize(width: 1280, height: 800),
                 to: url.appendingPathComponent("celebration-1280.png"))

        let sheet = ZStack {
            RootView(initialSection: .today).environmentObject(store)
            Color.black.opacity(0.45)
            FinishSheet(task: finishedTask).environmentObject(store)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 30, x: 0, y: 20)
        }
        .environment(\.colorScheme, .light)
        .frame(width: 1280, height: 800)
        snapshot(sheet, size: NSSize(width: 1280, height: 800),
                 to: url.appendingPathComponent("finish-sheet-1280.png"))


        // the week block sheet: editing a repeating block, and a new one with days picked
        let editBlock = Sample.blocks.first!
        let editSheet = ZStack {
            RootView(initialSection: .week).environmentObject(store)
            Color.black.opacity(0.45)
            BlockSheet(block: editBlock).environmentObject(store)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 30, x: 0, y: 20)
        }
        .environment(\.colorScheme, .light)
        .frame(width: 1280, height: 800)
        snapshot(editSheet, size: NSSize(width: 1280, height: 800),
                 to: url.appendingPathComponent("block-sheet-edit-1280.png"))

        let newSheet = ZStack {
            RootView(initialSection: .week).environmentObject(store)
            Color.black.opacity(0.45)
            BlockSheet(day: "2026-12-22").environmentObject(store)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 30, x: 0, y: 20)
        }
        .environment(\.colorScheme, .dark)
        .frame(width: 1280, height: 800)
        snapshot(newSheet, size: NSSize(width: 1280, height: 800),
                 to: url.appendingPathComponent("block-sheet-new-1280-dark.png"))

        // Tasks with a category chosen: the chip that is lit has to match the rows.
        let taskVariants: [(String, String?, Double)] = [
            ("tasks-everything", nil, 1280),
            ("tasks-kdp", "p1", 1280),
            ("tasks-kdp-narrow", "p1", 1024)
        ]
        for (name, project, width) in taskVariants {
            let view = RootView(initialSection: .tasks, tasksPhase: "open", tasksProject: project)
                .environmentObject(store)
                .environment(\.colorScheme, .light)
                .frame(width: width, height: 800)
            snapshot(view, size: NSSize(width: width, height: 800),
                     to: url.appendingPathComponent("\(name).png"))
        }

        // the stopwatch, twice, six seconds apart: it has to move on its own
        captureTick(store, to: url)

        let dark = RootView(initialSection: .today)
            .environmentObject(store)
            .environment(\.colorScheme, .dark)
            .frame(width: 1280, height: 800)
        snapshot(dark, size: NSSize(width: 1280, height: 800),
                 to: url.appendingPathComponent("today-1280-dark.png"))

        exit(0)
    }

    /// The same hosted screen, twice, six seconds apart, with the clock running.
    /// One window, one store, one started task: if the stopwatch were frozen both
    /// shots would carry identical digits. This is the proof that it ticks by itself.
    static func captureTick(_ store: Store, to url: URL) {
        let size = NSSize(width: 1280, height: 800)
        let view = RootView(initialSection: .today)
            .environmentObject(store)
            .environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.orderFrontRegardless()
        pump(1.2)

        let first = shot(hosting)
        let firstTimer = runningTimer(store)
        let firstLeft = runningBlockLeft(store)
        pump(6.5)
        let second = shot(hosting)
        let secondTimer = runningTimer(store)
        let secondLeft = runningBlockLeft(store)
        // A minute later, so the coarser numbers have to move too: the block's time
        // left is whole minutes, and it only proves itself across a minute boundary.
        pump(58)
        let third = shot(hosting)
        let thirdTimer = runningTimer(store)
        let thirdLeft = runningBlockLeft(store)

        if let data = first { try? data.write(to: url.appendingPathComponent("tick-1.png")) }
        if let data = second { try? data.write(to: url.appendingPathComponent("tick-2.png")) }
        if let data = third { try? data.write(to: url.appendingPathComponent("tick-3.png")) }
        print("TICK first=\(firstTimer) second=\(secondTimer) third=\(thirdTimer) blockLeft=\(firstLeft)/\(secondLeft)/\(thirdLeft) bytes=\(first?.count ?? 0)/\(second?.count ?? 0)/\(third?.count ?? 0)")
        window.orderOut(nil)
    }

    /// The stopwatch text Today shows, computed the same way the view does.
    private static func runningTimer(_ store: Store) -> String {
        guard let task = (store.state?.tasks ?? []).first(where: { $0.state == "doing" }),
              let started = task.started_at, let date = iso(started) else { return "-" }
        let seconds = max((task.minutes ?? 0) * 60, Int(store.now.timeIntervalSince(date)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// How long the running block has left, the number under RUNNING NOW.
    private static func runningBlockLeft(_ store: Store) -> String {
        let today = store.state?.stats.today ?? ""
        guard let block = (store.state?.week?.blocks ?? []).first(where: {
            blockPhase($0, today: today, now: clockMinutes(store.now)) == .running
        }), let end = blockMins(block.end_time) else { return "-" }
        return minutesLabel(end - clockMinutes(store.now))
    }

    private static func pump(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func shot(_ view: NSView) -> Data? {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    private static func snapshot<V: View>(_ view: V, size: NSSize, to url: URL) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.9))
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()

        let rect = hosting.bounds
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: rect) {
            hosting.cacheDisplay(in: rect, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
                print("CAPTURED \(url.lastPathComponent) \(png.count) bytes")
                window.orderOut(nil)
                return
            }
        }
        print("CAPTURE_FAILED \(url.lastPathComponent)")
        window.orderOut(nil)
    }
}
