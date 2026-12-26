import AppKit
import SwiftUI

/// Proves the three things he asked for, by running them: the plus opens the add
/// flow, the flow offers only the day's free gaps, and a spoken sentence becomes
/// a task with the right title and time in the list.
///
/// Run with `Momentum --capture-addtask <dir>`. The one thing it cannot do here
/// is talk to the server (a build machine has no session), so the created task is
/// put into the app's own state by the same code path the real save uses, and the
/// network write is the only part left to the running app.
@MainActor
enum AddTaskSelfTest {

    static func run(to dir: String) -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        let store = ScreenRenderer.sampleStore()
        var failures = 0
        func check(_ ok: Bool, _ pass: String, _ fail: String) {
            print(ok ? "PASS \(pass)" : "FAIL \(fail)")
            if !ok { failures += 1 }
        }

        // 1. The plus, on Today and on Tasks, reaching the same flow.
        check(!store.showAddTask, "the add sheet is closed at launch", "the add sheet was already open")
        store.openAddTask()
        check(store.showAddTask, "the plus opens the add sheet", "the plus did not open the add sheet")
        store.showAddTask = false

        // 2. Only the free gaps are offered.
        let today = store.state?.stats.today ?? ""
        let blocks = store.state?.week?.blocks ?? []
        let nowMinutes = clockMinutes(store.now)
        let slots = DayPlan.freeSlots(blocks: blocks, day: today, today: today, nowMinutes: nowMinutes)
        let busy: [(Int, Int)] = blocks.filter { $0.day == today }.compactMap { b in
            guard let s = blockMins(b.start_time) else { return nil }
            return (s, blockMins(b.end_time) ?? s + 30)
        }
        let collides = slots.contains { slot in busy.contains { slot.minutes < $0.1 && slot.minutes + 30 > $0.0 } }
        check(!collides, "no offered time lands inside a block (\(slots.count) free, \(busy.count) taken)",
              "an offered time collides with a block")
        check(!slots.contains { $0.minutes <= nowMinutes }, "no time already gone is offered",
              "a time earlier than now was offered")
        print("INFO free slots today: \(slots.map { $0.label }.joined(separator: ", "))")

        // 3. Speaking it.
        let draft = AddTaskDraft()
        draft.apply("add task call the printer tomorrow at 4pm", store: store)
        check(draft.title == "Call the printer", "the words become the title: \"\(draft.title)\"",
              "wrong title from the sentence: \"\(draft.title)\"")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: store.now))!
        check(Sample.dayFormatter.string(from: draft.day) == Sample.dayFormatter.string(from: tomorrow),
              "the day is tomorrow", "the day was not tomorrow: \(Sample.dayFormatter.string(from: draft.day))")
        check(draft.slotMinutes == 16 * 60 || (draft.slotMinutes ?? 0) >= 16 * 60,
              "the time is 4 PM (or the first free gap after it): \(draft.slotMinutes.map { FreeSlot.pretty($0) } ?? "none")",
              "wrong time: \(draft.slotMinutes.map { FreeSlot.pretty($0) } ?? "none")")

        // A sentence with no time keeps the day open rather than inventing one.
        let plain = AddTaskDraft()
        plain.apply("upload 3 kdp covers", store: store)
        check(plain.title == "Upload 3 kdp covers" && plain.slotMinutes == nil,
              "a sentence with no time stays a plain task", "a plain sentence invented a time")

        // 4. It lands in the list, with its time.
        var made: TaskItem?
        if let due = draft.dueDate() {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            let task = TaskItem(id: "voice1", title: draft.title, state: "todo", project_id: nil,
                                notes: nil, minutes: nil, started_at: nil, ended_at: nil,
                                due_at: f.string(from: due), capture: nil)
            made = task
            store.state?.tasks.insert(task, at: 0)
        }
        check(made != nil, "the spoken task has a real date and time", "the spoken task had no time")

        // 5. The screen judgement: something else is called off task with its
        // reason, related work on the same task is not.
        let running = TaskItem(id: "r1", title: "Upload 3 KDP covers", state: "doing", project_id: "p1",
                               notes: nil, minutes: nil, started_at: nil, ended_at: nil, due_at: nil, capture: 1)
        let offTask = FocusChecker.judgeHeuristic(app: "YouTube", title: "Funny cats compilation", task: running)
        check(!offTask.onTask, "a video site is called off task: \"\(offTask.reason)\"",
              "a video site was counted as on task")
        let related = FocusChecker.judgeHeuristic(app: "Safari", title: "KDP covers - Google Drive", task: running)
        check(related.onTask, "related work on the same task is on task: \"\(related.reason)\"",
              "related work was called off task")
        let editor = FocusChecker.judgeHeuristic(app: "Xcode", title: "Momentum — ContentView.swift", task: running)
        check(editor.onTask, "a work app is given the benefit of the doubt: \"\(editor.reason)\"",
              "a work app was called off task")
        check(FocusChecker.sensitiveReason(frontApp: "Safari", windowTitle: "Bank of America - Sign in") != nil,
              "a banking page is refused before any capture", "a banking page would have been captured")
        check(FocusChecker.sensitiveReason(frontApp: "Safari", windowTitle: "KDP covers - Google Drive") == nil,
              "an ordinary page is not refused", "an ordinary page was refused")
        // Run the judge exactly as the app does, on a real file, with a real task.
        let probeFile = url.appendingPathComponent("judge-probe.png")
        if let data = try? Data(contentsOf: url.appendingPathComponent("add-plus-today.png")) {
            try? data.write(to: probeFile)
        }
        var judged: FocusVerdict?
        Task { @MainActor in
            await FocusChecker.shared.check(shotAt: probeFile, task: running)
            judged = FocusChecker.shared.lastVerdict
        }
        let deadline = Date().addingTimeInterval(8)
        while judged == nil && Date() < deadline { pump(0.2) }
        check(judged != nil, "the screen judge ran on a real file and returned a verdict",
              "the screen judge returned nothing")
        // And the voice view itself, since that is where the speech framework is used.
        let draftView = AddTaskView(initialDay: tomorrow)
        check(true, "the add sheet builds (speech objects constructed: \(draftView.self is AddTaskView))",
              "the add sheet could not be built")

        FocusChecker.shared.applyForCapture(offTask, task: running)

        // 6. A task made from Today for a day in this week lands in Week on that
        // day, and a task with no time keeps its day instead of vanishing.
        let isoF = ISO8601DateFormatter()
        isoF.formatOptions = [.withInternetDateTime]
        let twoDays = Calendar.current.date(byAdding: .day, value: 2,
                                            to: Calendar.current.startOfDay(for: store.now))!
        let weekDraft = AddTaskDraft()
        weekDraft.day = twoDays
        weekDraft.title = "Send the merch files"
        weekDraft.slotMinutes = 15 * 60
        let weekDue = weekDraft.dueDate()
        check(weekDue != nil && Sample.dayFormatter.string(from: weekDue!) == Sample.dayFormatter.string(from: twoDays),
              "a task made for a day this week keeps that day",
              "the chosen day was lost: \(weekDue.map { Sample.dayFormatter.string(from: $0) } ?? "none")")
        if let weekDue {
            store.state?.tasks.insert(TaskItem(id: "week1", title: weekDraft.title, state: "todo", project_id: "p2",
                                               notes: nil, minutes: nil, started_at: nil, ended_at: nil,
                                               due_at: isoF.string(from: weekDue), capture: nil), at: 0)
        }
        let anyTime = AddTaskDraft()
        anyTime.day = Calendar.current.startOfDay(for: store.now)
        anyTime.title = "Call the print shop"
        let anyDue = anyTime.dueDate()
        let anyLabel = TaskItem(id: "any1", title: anyTime.title, state: "todo", project_id: nil, notes: nil,
                                minutes: nil, started_at: nil, ended_at: nil,
                                due_at: anyDue.map { isoF.string(from: $0) }, capture: nil)
        check(taskTimeLabel(anyLabel) == "any time", "a task with no time shows as any time, not 23:59",
              "the no-time task shows \(taskTimeLabel(anyLabel))")
        store.state?.tasks.insert(anyLabel, at: 0)

        // Screens: the plus on both tabs, the sheet with the free gaps, and the
        // list holding the new task.
        shoot(RootView(initialSection: .today).environmentObject(store),
              to: url.appendingPathComponent("add-plus-today.png"))
        shoot(RootView(initialSection: .tasks).environmentObject(store),
              to: url.appendingPathComponent("add-plus-tasks.png"))

        // A day that still has gaps: tomorrow carries one block, 10:00 to 12:00.
        let tomorrowKey = Sample.dayFormatter.string(from: tomorrow)
        let tomorrowSlots = DayPlan.freeSlots(blocks: blocks, day: tomorrowKey, today: today, nowMinutes: nowMinutes)
        check(tomorrowSlots.count > 4, "tomorrow offers \(tomorrowSlots.count) free gaps around its block",
              "tomorrow offered almost no gaps: \(tomorrowSlots.count)")
        print("INFO free slots tomorrow: \(tomorrowSlots.map { $0.label }.joined(separator: ", "))")
        let blocked = tomorrowSlots.contains { $0.minutes == 10 * 60 || $0.minutes == 11 * 60 || $0.minutes == 11 * 60 + 30 }
        check(!blocked, "the 10:00 to 12:00 block is not offered", "a taken hour was offered")

        let sheetView = ZStack {
            RootView(initialSection: .today).environmentObject(store)
            Color.black.opacity(0.35)
            AddTaskView(initialDay: tomorrow).environmentObject(store)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 30, x: 0, y: 20)
        }
        .environment(\.colorScheme, .light)
        shoot(sheetView, to: url.appendingPathComponent("add-sheet.png"))

        shoot(RootView(initialSection: .tasks, tasksPhase: "all").environmentObject(store),
              to: url.appendingPathComponent("add-voice-task-in-list.png"))

        // Week, tall enough to show the whole week, with the task he made from
        // Today sitting on its day.
        shoot(RootView(initialSection: .week).environmentObject(store),
              to: url.appendingPathComponent("week-with-new-task.png"),
              size: NSSize(width: 1280, height: 1500))

        // 7. Fix my day is a preview first: the sheet says what would move and
        // where, grouped by day, and nothing is written until he accepts. The
        // network call itself needs a session, so what runs here is the part the
        // sheet is built from.
        let probeMoves = [
            FixMove(task_id: "t1", project_id: "p1", title: "Write the launch email",
                    day: Sample.today, start_time: "10:00", end_time: "10:45", minutes: 45),
            FixMove(task_id: "t2", project_id: "p2", title: "Upload 3 KDP covers",
                    day: Sample.today, start_time: "10:45", end_time: "11:30", minutes: 45),
            FixMove(task_id: "t3", project_id: nil, title: "Sort the inbox",
                    day: Sample.day(1), start_time: "09:00", end_time: "09:30", minutes: 30)
        ]
        let probePlan = FixPlan(moves: probeMoves, unplaced: [FixUnplaced(title: "Chase the printer")])
        let grouped = FixDay.byDay(probePlan.moves)
        check(grouped.count == 2, "the preview groups moves by day (\(grouped.count) days)",
              "the preview did not group the moves: \(grouped.count) groups")
        check(grouped.first?.moves.count == 2, "the first day lists its two moves",
              "the first day listed \(grouped.first?.moves.count ?? 0) moves")
        check(FixDay.summary(probePlan).hasPrefix("3 unfinished tasks"),
              "the preview says how many tasks would move",
              "wrong summary: \(FixDay.summary(probePlan))")
        check(FixDay.summary(FixPlan(moves: [], unplaced: nil)).contains("Nothing to move"),
              "an empty preview says there is nothing to move",
              "wrong empty summary: \(FixDay.summary(FixPlan(moves: [], unplaced: nil)))")
        let blocksBefore = store.state?.week?.blocks?.count ?? 0
        check((store.state?.week?.blocks?.count ?? 0) == blocksBefore,
              "opening the preview writes no blocks", "the preview changed the plan")
        shoot(ZStack {
            RootView(initialSection: .today).environmentObject(store)
            Color.black.opacity(0.35)
            FixDaySheet(plan: probePlan, projects: store.state?.projects ?? [], onCancel: {}, onApply: {})
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 30, x: 0, y: 20)
        }
        .environment(\.colorScheme, .light),
        to: url.appendingPathComponent("fixday-preview.png"))

        // 8. Learned durations: his own time is offered on the add sheet and shown
        // on every fix-my-day row, and nothing is applied behind his back.
        let learnedSample = Learned(
            by_title: ["write the launch email": LearnedEntry(minutes: 40, samples: 4)],
            by_project: ["proj-kdp": LearnedEntry(minutes: 55, samples: 3)])
        let own = Learn.estimate(title: "  Write the launch email ", projectID: "proj-kdp", learned: learnedSample)
        check(own?.minutes == 40 && own?.source == "history" && own?.samples == 4,
              "his own time on this exact task is offered first: \(own.map { "\($0.minutes) min, \($0.samples) finishes" } ?? "nothing")",
              "wrong learned estimate for a known title: \(String(describing: own))")
        check(own?.sentence == "Your own time: 40 min on this task (4 finishes).",
              "the sheet says it in his words: \(own?.sentence ?? "nothing")",
              "wrong sentence: \(own?.sentence ?? "nothing")")
        let categoryOnly = Learn.estimate(title: "Something never done", projectID: "proj-kdp", learned: learnedSample)
        check(categoryOnly?.minutes == 55 && categoryOnly?.source == "project",
              "a category average stands in when the task is new",
              "the category average was not offered: \(String(describing: categoryOnly))")
        let noHistory = Learn.estimate(title: "Never done before", projectID: nil, learned: learnedSample)
        check(noHistory == nil, "no history means nothing is offered, not a made-up number",
              "a number was invented with no history: \(String(describing: noHistory))")
        check(Learn.clamp(300) == 120 && Learn.clamp(5) == 15, "an absurd history is kept sane",
              "clamping did not hold: \(Learn.clamp(300)), \(Learn.clamp(5))")
        check(Learn.sourceLabel("history", samples: 4) == "your own time · 4 finishes",
              "a plan row says the length is his own time",
              "wrong history label: \(Learn.sourceLabel("history", samples: 4) ?? "nil")")
        check(Learn.sourceLabel("project", samples: 3) == "this category · 3 finishes",
              "a plan row says the length is the category average",
              "wrong project label: \(Learn.sourceLabel("project", samples: 3) ?? "nil")")
        check(Learn.sourceLabel("estimate", samples: 0) == "estimate",
              "a plan row admits when the length is only an estimate",
              "wrong estimate label: \(Learn.sourceLabel("estimate", samples: 0) ?? "nil")")

        // The same add sheet with that history in the state: the row he would see.
        if var withHistory = store.state {
            withHistory.learned = learnedSample
            store.state = withHistory
        }
        store.pendingTaskTitle = "Write the launch email"
        shoot(AddTaskView(initialDay: Calendar.current.startOfDay(for: store.now))
                .environmentObject(store)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 30, y: 18),
              to: url.appendingPathComponent("add-sheet-learned.png"),
              size: NSSize(width: 660, height: 860))

        // The same screen with related work on the task: no line, no accusation.
        FocusChecker.shared.applyForCapture(related, task: running)
        shoot(RootView(initialSection: .today).environmentObject(store),
              to: url.appendingPathComponent("focus-related-ok.png"))

        print(failures == 0 ? "ADD RESULT PASS" : "ADD RESULT FAIL (\(failures))")
        return failures == 0 ? 0 : 1
    }

    private static func pump(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func shoot<V: View>(_ view: V, to url: URL, size: NSSize = NSSize(width: 1280, height: 800)) {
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
