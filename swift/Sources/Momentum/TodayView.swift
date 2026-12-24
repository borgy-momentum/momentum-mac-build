import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    /// Observed, so the capture pill flips the moment the permission does.
    @StateObject private var capture = CaptureAgent.shared
    /// The fix-my-day preview, when it is open. Nothing is written until he
    /// presses the button in the sheet.
    @State private var fixBox: FixPlanBox?
    @State private var fixing = false

    private var doing: [TaskItem] { (store.state?.tasks ?? []).filter { $0.state == "doing" } }
    private var doneToday: [LogEntry] { Array((store.state?.log ?? []).prefix(4)) }

    /// Ask the server what it would do, without writing anything.
    private func loadFixPlan() async {
        guard !fixing else { return }
        fixing = true
        defer { fixing = false }
        do {
            let plan = try await API.shared.planFix()
            fixBox = FixPlanBox(plan: plan)
        } catch {
            store.error = error.localizedDescription
        }
    }

    /// Commit exactly the moves he was shown, then reload so the day shows them.
    private func commitFix(_ plan: FixPlan) async {
        guard !plan.moves.isEmpty else { fixBox = nil; return }
        do {
            _ = try await API.shared.applyFix(moves: plan.moves)
            fixBox = nil
            await store.refresh()
        } catch {
            store.error = error.localizedDescription
        }
    }

    private var today: String { store.state?.stats.today ?? "" }

    private var todayBlocks: [PlanBlock] {
        (store.state?.week?.blocks ?? [])
            .filter { $0.day == today }
            .sorted { ($0.start_time ?? "") < ($1.start_time ?? "") }
    }

    /// Today's blocks without the ones whose window has gone by, one row per
    /// recurring block.
    private var liveBlocks: [PlanBlock] {
        nextOccurrences(todayBlocks.filter { blockPhase($0, today: today) != .missed && blockPhase($0, today: today) != .past }, today: today)
    }

    /// A block that went by without being started is not still up next.
    private var missedBlocks: [PlanBlock] {
        todayBlocks.filter {
            let phase = blockPhase($0, today: today)
            return phase == .missed || phase == .past
        }
    }

    private func hasRunningTask(_ block: PlanBlock) -> Bool {
        guard let id = block.task_id else { return false }
        return (store.state?.tasks ?? []).contains { $0.id == id && $0.state == "doing" }
    }

    private var runningBlocks: [PlanBlock] {
        liveBlocks.filter { blockPhase($0, today: today) == .running && !hasRunningTask($0) }
    }

    private var upcomingBlocks: [PlanBlock] {
        liveBlocks.filter { blockPhase($0, today: today) == .planned && !hasRunningTask($0) }
    }

    var body: some View {
        let user = store.state?.user
        let stats = store.state?.stats

        HeroCard(done: stats?.done_today ?? 0,
                 minutes: stats?.minutes_today ?? 0,
                 streak: user?.streak_days ?? 0,
                 xp: user?.xp ?? 0,
                 level: user?.level ?? 1,
                 progress: user.map { u in u.xp_for_next > 0 ? Double(u.xp_into_level) / Double(u.xp_for_next) : 0 } ?? 0)

        Button {
            Task { await loadFixPlan() }
        } label: {
            HStack(spacing: 8) {
                if fixing { ProgressView().controlSize(.small) }
                Text(fixing ? "Working out the day" : "Fix my day")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text(scheme))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: Theme.rMD).fill(Theme.accentSoft(scheme)))
        }
        .buttonStyle(.plain)
        .disabled(fixing)
        .sheet(item: $fixBox) { box in
            FixDaySheet(plan: box.plan,
                        projects: store.state?.projects ?? [],
                        onCancel: { fixBox = nil },
                        onApply: { Task { await commitFix(box.plan) } })
                .environment(\.colorScheme, scheme)
        }

        ForEach(doing) { task in
            NowCard(title: task.title,
                    meta: meta(task),
                    timer: timer(task),
                    capture: capture.state(for: task),
                    onFinish: { store.beginFinish(task) },
                    onPause: { Task { await store.reopen(task) } },
                    onToggleCapture: { Task { await store.setCapture(task, (task.capture ?? 1) == 0) } },
                    onFixPermission: { capture.openSettings() })
        }

        ForEach(runningBlocks) { block in
            BlockNowCard(block: block)
        }

        SectionHead(title: "Up next", link: "See all")
        let upBlocks = Array(upcomingBlocks.prefix(6))
        let spokenFor = representedTaskIds(todayBlocks, tasks: store.state?.tasks ?? [], today: today)
        let upTasks = Array((store.state?.tasks ?? [])
            .filter { $0.state == "todo" && !spokenFor.contains($0.id) }
            .prefix(max(0, 6 - upBlocks.count)))
        if upBlocks.isEmpty && upTasks.isEmpty {
            EmptyBox(title: "Nothing queued", subtitle: "Add the first thing you want to move today.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(upBlocks) { block in BlockCard(block: block, today: today) }
                ForEach(upTasks) { task in TaskCard(task: task) }
            }
        }

        if !missedBlocks.isEmpty {
            SectionHead(title: "Missed today")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(missedBlocks) { block in BlockCard(block: block, today: today) }
            }
        }

        if !doneToday.isEmpty {
            SectionHead(title: "Finished today")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(doneToday) { entry in
                    HStack(spacing: 12) {
                        Circle().fill(Theme.success).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.summary)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.text(scheme))
                            Text("\(shortTime(entry.created_at)) · \(entry.minutes ?? 0) min")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.muted(scheme))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(radius: Theme.rLG)
                }
            }
        }
    }

    private func meta(_ task: TaskItem) -> String {
        let project = store.projectName(task.project_id) ?? "No project"
        if let started = task.started_at, let date = iso(started) {
            return "\(project) · started \(date.formatted(date: .omitted, time: .shortened))"
        }
        return project
    }

    /// The stopwatch. It is computed from the app clock, which is republished every
    /// second, so this string is rebuilt on each tick and the digits move by
    /// themselves while a task is running.
    private func timer(_ task: TaskItem) -> String {
        var seconds = (task.minutes ?? 0) * 60
        if let started = task.started_at, let date = iso(started) {
            seconds = max(seconds, Int(store.now.timeIntervalSince(date)))
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

func iso(_ value: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
}

func shortTime(_ value: String) -> String {
    if let date = iso(value) { return date.formatted(date: .omitted, time: .shortened) }
    return value
}
