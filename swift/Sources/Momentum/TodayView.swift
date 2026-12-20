import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    private var doing: [TaskItem] { (store.state?.tasks ?? []).filter { $0.state == "doing" } }
    private var upNext: [TaskItem] { Array((store.state?.tasks ?? []).filter { $0.state == "todo" }.prefix(6)) }
    private var doneToday: [LogEntry] { Array((store.state?.log ?? []).prefix(4)) }

    var body: some View {
        let user = store.state?.user
        let stats = store.state?.stats

        HeroCard(done: stats?.done_today ?? 0,
                 minutes: stats?.minutes_today ?? 0,
                 streak: user?.streak_days ?? 0,
                 xp: user?.xp ?? 0,
                 level: user?.level ?? 1,
                 progress: user.map { u in u.xp_for_next > 0 ? Double(u.xp_into_level) / Double(u.xp_for_next) : 0 } ?? 0)

        ForEach(doing) { task in
            NowCard(title: task.title,
                    meta: meta(task),
                    timer: timer(task),
                    captures: (task.capture ?? 1) != 0,
                    onFinish: { store.beginFinish(task) },
                    onPause: { Task { await store.reopen(task) } },
                    onToggleCapture: { Task { await store.setCapture(task, (task.capture ?? 1) == 0) } })
        }

        SectionHead(title: "Up next", link: "See all")
        if upNext.isEmpty {
            EmptyBox(title: "Nothing queued", subtitle: "Add the first thing you want to move today.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(upNext) { task in TaskCard(task: task) }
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

    private func timer(_ task: TaskItem) -> String {
        var seconds = (task.minutes ?? 0) * 60
        if let started = task.started_at, let date = iso(started) {
            seconds = max(seconds, Int(Date().timeIntervalSince(date)))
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
