import SwiftUI

// MARK: - Tasks

struct TasksView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    /// Two filters, like the web: which state a row is in, and which category it
    /// belongs to. Keeping them separate is what makes the chip that is lit match
    /// the rows underneath it, whichever chip he taps.
    @State private var phase = "open"
    @State private var project: String?

    /// The captures open the page with a category already chosen; the app itself
    /// always starts on To do with no category.
    init(phase: String = "open", project: String? = nil) {
        _phase = State(initialValue: phase)
        _project = State(initialValue: project)
    }

    private var filtered: [TaskItem] {
        var all = store.state?.tasks ?? []
        switch phase {
        case "doing": all = all.filter { $0.state == "doing" }
        case "done": all = all.filter { $0.state == "done" }
        case "all": break
        default: all = all.filter { $0.state == "todo" }
        }
        // A category shows exactly its own work. A task with no category, or one
        // whose project no longer exists, can only ever match under Everything.
        if let project { all = all.filter { $0.project_id == project } }
        return all
    }

    private var projects: [Project] { store.state?.projects ?? [] }

    private var today: String { store.state?.stats.today ?? "" }

    /// Blocks are the plan he actually looks at, so they belong in this list too,
    /// one row per recurring block: its next occurrence, not all seven days.
    private var blocks: [PlanBlock] {
        var list = nextOccurrences(store.state?.week?.blocks ?? [], today: today,
                                   keepDone: phase == "done" || phase == "all")
        switch phase {
        case "doing":
            list = list.filter { blockPhase($0, today: today) == .running }
        case "done":
            list = list.filter { blockPhase($0, today: today) == .done }
        case "all":
            break
        default:
            list = list.filter {
                let st = blockPhase($0, today: today)
                return st == .planned || st == .running || st == .past
            }
        }
        if let project {
            list = list.filter { $0.project_id == project }
        }
        return list
    }

    /// Tasks the blocks on screen already speak for.
    private var shownTasks: [TaskItem] {
        let spokenFor = representedTaskIds(blocks, tasks: filtered, today: today)
        return filtered.filter { !spokenFor.contains($0.id) }
    }

    var body: some View {
        SectionHead(title: "Tasks", link: "+ New")
        chips
        if shownTasks.isEmpty && blocks.isEmpty {
            EmptyBox(title: "Nothing here", subtitle: "Finish something and it will land here.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(blocks) { block in BlockCard(block: block, today: today) }
                ForEach(shownTasks) { task in TaskCard(task: task) }
            }
        }
    }

    /// One row that scrolls sideways instead of squeezing: a label never breaks
    /// across two lines, however many categories he has.
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("To do", "open")
                chip("Doing", "doing")
                chip("Done", "done")
                chip("Everything", "all")
                ForEach(projects) { item in
                    projectChip(item)
                }
            }
            .padding(.vertical, 2)
            .padding(.trailing, 24)
        }
    }

    private func chip(_ label: String, _ value: String) -> some View {
        let on = phase == value
        return Button {
            phase = value
            project = nil          // a state chip means the whole list, like the web
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(on ? Theme.accent(scheme) : Theme.card(scheme))
                .foregroundStyle(on ? .white : Theme.text2(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func projectChip(_ item: Project) -> some View {
        let on = project == item.id
        return Button {
            project = on ? nil : item.id   // tap again to go back to everything
        } label: {
            Text("\(item.emoji) \(item.name)")
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(on ? Theme.accent(scheme) : Theme.card(scheme))
                .foregroundStyle(on ? .white : Theme.text2(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Week

struct WeekView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var sheet: BlockTarget?

    private var week: Week? { store.state?.week }
    private var blocks: [PlanBlock] { week?.blocks ?? [] }
    /// Always the seven days of the week, so a day with nothing planned still
    /// has an Add block button.
    private var days: [String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let start = week?.week_start, let base = formatter.date(from: start) else {
            return Array(Set(blocks.map { $0.day })).sorted()
        }
        return (0..<7).map { offset in
            formatter.string(from: base.addingTimeInterval(Double(offset) * 86400))
        }
    }

    var body: some View {
        SectionHead(title: "This week", link: "\(week?.days_left ?? 0) days left")
        weekHero
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                  alignment: .leading, spacing: 10) {
            ForEach(days, id: \.self) { day in
                dayCard(day)
            }
        }
        .sheet(item: $sheet) { target in
            BlockSheet(day: target.day, block: target.block)
                .environmentObject(store)
        }
    }

    private var weekHero: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(week?.done_blocks ?? 0)/\(week?.planned_blocks ?? 0) blocks")
                    .font(.system(size: 34, weight: .black))
                    .tracking(-1.5)
                    .foregroundStyle(Theme.text(scheme))
                Text("\(week?.done_tasks ?? 0) tasks finished · \(week?.done_minutes ?? 0)m")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted(scheme))
            }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text("🔥 \(store.state?.user.pledge_streak ?? 0)")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Theme.text(scheme))
                Text("weeks met")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted(scheme))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Tasks that belong to a day: the ones with a time on it, plus the ones he
    /// made for that day without a time. A task created anywhere lands here.
    private func tasks(on day: String) -> [TaskItem] {
        (store.state?.tasks ?? [])
            .filter { t in
                guard t.state != "done", let due = t.due_at, let date = iso(due) else { return false }
                return Sample.dayFormatter.string(from: date) == day
            }
            .sorted { ($0.due_at ?? "") < ($1.due_at ?? "") }
    }

    /// Nothing chosen for them yet, so they sit with today rather than vanishing.
    private var undatedTasks: [TaskItem] {
        (store.state?.tasks ?? []).filter { $0.state != "done" && $0.due_at == nil }
    }

    private func dayCard(_ day: String) -> some View {
        let dayBlocks = blocks.filter { $0.day == day }
        let dayTasks = tasks(on: day)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(dayLabel(day))
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(Theme.muted(scheme))
                Spacer(minLength: 0)
                Text(summary(dayBlocks, dayTasks))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted(scheme))
            }
            ForEach(dayBlocks) { block in
                Button {
                    sheet = BlockTarget(day: nil, block: block)
                } label: {
                HStack(spacing: 10) {
                    Circle().fill(colour(block.result)).frame(width: 9, height: 9)
                    Text("\(block.start_time ?? "--")-\(block.end_time ?? "")")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.muted(scheme))
                        .lineLimit(1)
                        .fixedSize()
                    Text(block.label ?? "Work")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    Spacer(minLength: 6)
                    if let badge = repeatLabel(block) {
                        Text(badge)
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.accentSoft(scheme))
                            .foregroundStyle(Theme.accent(scheme))
                            .clipShape(Capsule())
                            .fixedSize()
                            .layoutPriority(0)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Theme.card2(scheme))
                .clipShape(RoundedRectangle(cornerRadius: Theme.rSM, style: .continuous))
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ForEach(dayTasks) { task in weekTaskRow(task) }
            if day == (store.state?.stats.today ?? "") {
                ForEach(undatedTasks) { task in weekTaskRow(task) }
            }
            Button("+ Add block") { sheet = BlockTarget(day: day, block: nil) }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.accent(scheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.rSM, style: .continuous)
                        .stroke(Theme.line(scheme), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 20)
    }

    /// "↻ Mon Wed Fri" for a repeating block, nothing for a one-off.
    private func repeatLabel(_ block: PlanBlock) -> String? {
        guard let kind = block.repeat_kind, kind != "once" else { return nil }
        if kind == "daily" { return "↻ Daily" }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let days = (block.repeat_days ?? "").split(separator: ",").compactMap { Int($0) }.sorted()
        if days.isEmpty { return "↻ Repeats" }
        if days.count == 7 { return "↻ Daily" }
        return "↻ " + days.map { names[$0] }.joined(separator: " ")
    }

    private func summary(_ dayBlocks: [PlanBlock], _ dayTasks: [TaskItem]) -> String {
        var parts: [String] = []
        if !dayBlocks.isEmpty { parts.append("\(dayBlocks.count) block\(dayBlocks.count == 1 ? "" : "s") · \(totalHours(dayBlocks))") }
        if !dayTasks.isEmpty { parts.append("\(dayTasks.count) task\(dayTasks.count == 1 ? "" : "s")") }
        return parts.isEmpty ? "nothing planned" : parts.joined(separator: " · ")
    }

    private func weekTaskRow(_ task: TaskItem) -> some View {
        HStack(spacing: 10) {
            Circle().strokeBorder(Theme.line(scheme), lineWidth: 2).frame(width: 11, height: 11)
            Text(taskTimeLabel(task))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.muted(scheme))
                .lineLimit(1)
                .fixedSize()
            Text(task.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text(scheme))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Spacer(minLength: 6)
            if let name = store.projectName(task.project_id) {
                Text(name)
                    .font(.system(size: 11.5, weight: .bold))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.card2(scheme))
                    .foregroundStyle(Theme.text2(scheme))
                    .clipShape(Capsule())
                    .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(Theme.card2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: Theme.rSM, style: .continuous))
    }

    private func dayLabel(_ day: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: day) else { return day }
        return date.formatted(.dateTime.weekday(.abbreviated)).uppercased() + " " + date.formatted(.dateTime.day())
    }

    private func totalHours(_ list: [PlanBlock]) -> String {
        var minutes = 0
        for block in list {
            guard let start = block.start_time, let end = block.end_time else { continue }
            let parts = { (value: String) -> Int in
                let bits = value.split(separator: ":")
                return (Int(bits.first ?? "0") ?? 0) * 60 + (bits.count > 1 ? (Int(bits[1]) ?? 0) : 0)
            }
            minutes += max(0, parts(end) - parts(start))
        }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    private func colour(_ result: String) -> Color {
        switch result {
        case "done": return Theme.success
        case "missed": return Theme.warn
        default: return Theme.muted(scheme)
        }
    }
}

// MARK: - Log

struct LogView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SectionHead(title: "Work log", link: "+ Log work")
        let entries = store.state?.log ?? []
        if entries.isEmpty {
            EmptyBox(title: "Nothing logged yet", subtitle: "Finished work shows up here.")
        } else {
            SectionHead(title: "Today")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                      alignment: .leading, spacing: 12) {
                ForEach(entries) { entry in
                    HStack(spacing: 12) {
                        Circle().fill(Theme.success).frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.summary)
                                .font(.system(size: 15.5, weight: .semibold))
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
}

// MARK: - You

struct YouView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let user = store.state?.user
        let projects = store.state?.projects ?? []
        SectionHead(title: "You")

        HStack(alignment: .top, spacing: 26) {
            profileCard(user)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                      alignment: .leading, spacing: 10) {
                StatTile(value: "\(user?.xp ?? 0)", label: "Total XP")
                StatTile(value: "🔥 \(user?.streak_days ?? 0)", label: "Day streak")
                StatTile(value: "\(store.state?.stats.done_today ?? 0)", label: "Tasks finished")
                StatTile(value: "\(store.state?.stats.minutes_today ?? 0) min", label: "Work today")
            }
        }

        SectionHead(title: "Reminders")
        ReminderSettings()
            .padding(.bottom, 6)

        SectionHead(title: "Ask Instinct", link: "Refresh") {
            Task { await store.loadCommands() }
        }
        AskInstinctBox()
            .padding(.bottom, 6)

        SectionHead(title: "Projects", link: "+ Add")
        VStack(spacing: 0) {
            ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                HStack(spacing: 12) {
                    Text(project.emoji)
                        .font(.system(size: 17))
                        .frame(width: 36, height: 36)
                        .background(Theme.card2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(project.name).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text(scheme))
                        Text("\(openCount(project)) open").font(.system(size: 12)).foregroundStyle(Theme.muted(scheme))
                    }
                    Spacer(minLength: 0)
                    IconBtn(system: "plus") {}
                }
                .padding(.vertical, 12)
                if index < projects.count - 1 {
                    Rectangle().fill(Theme.line(scheme)).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()

        HStack {
            Text("Password").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text(scheme))
            Spacer(minLength: 0)
            Text("Change the password for this account").font(.system(size: 13)).foregroundStyle(Theme.muted(scheme))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func openCount(_ project: Project) -> Int {
        (store.state?.tasks ?? []).filter { $0.project_id == project.id && $0.state != "done" }.count
    }

    private func profileCard(_ user: User?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(user?.emoji ?? "🎯")
                    .font(.system(size: 24))
                    .frame(width: 52, height: 52)
                    .background(Theme.card2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(user?.name ?? "You").font(.system(size: 19, weight: .heavy)).foregroundStyle(Theme.text(scheme))
                    Text(user?.email ?? "").font(.system(size: 13)).foregroundStyle(Theme.muted(scheme))
                }
                Spacer(minLength: 0)
            }
            HStack {
                Text("Level \(user?.level ?? 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text(scheme))
                Spacer(minLength: 0)
                Text("\(user?.xp_into_level ?? 0) / \(user?.xp_for_next ?? 300) XP")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.muted(scheme))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.card2(scheme))
                    Capsule()
                        .fill(Theme.accent(scheme))
                        .frame(width: geo.size.width * progress(user))
                }
            }
            .frame(height: 10)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func progress(_ user: User?) -> Double {
        guard let user, user.xp_for_next > 0 else { return 0 }
        return min(1, Double(user.xp_into_level) / Double(user.xp_for_next))
    }
}


/// The command box: type what you want done, it goes to the same queue the web
/// and phone apps write to. The worker runs the commands it knows itself, so the
/// answer is often there immediately.
struct AskInstinctBox: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var text = ""
    @State private var sending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Tell Instinct what to do...", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(Theme.card2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
                    .onSubmit { submit() }
                Button(sending ? "Sending" : "Send") { submit() }
                    .buttonStyle(FilledBtn())
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let err = store.commandError {
                Text(err).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.danger)
            }
            if store.commands.isEmpty {
                Text("Nothing sent yet. Whatever you type here goes to Instinct's queue.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted(scheme))
            } else {
                VStack(spacing: 8) {
                    ForEach(store.commands.prefix(8)) { item in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.text)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Theme.text(scheme))
                                    .fixedSize(horizontal: false, vertical: true)
                                if let result = item.result, !result.isEmpty {
                                    Text(result)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Theme.muted(scheme))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let error = item.error, !error.isEmpty {
                                    Text(error).font(.system(size: 12.5)).foregroundStyle(Theme.danger)
                                }
                            }
                            Spacer(minLength: 6)
                            Text(item.status)
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(statusBackground(item.status))
                                .foregroundStyle(statusColor(item.status))
                                .clipShape(Capsule())
                            if item.status == "queued" || item.status == "working" {
                                Button("Cancel") { Task { await store.cancelCommand(item.id) } }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.accent(scheme))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Theme.card2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
                    }
                }
            }
        }
        .padding(14)
        .card(radius: Theme.rLG)
        .task {
            // Snapshots render without a session; asking then only draws an error.
            guard !ProcessInfo.processInfo.arguments.contains("--capture-screens") else { return }
            await store.loadCommands()
        }
    }

    private func submit() {
        let body = text
        text = ""
        sending = true
        Task {
            await store.sendCommand(body)
            sending = false
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "done": return Theme.hex(0x0E9F6E)
        case "failed": return Theme.danger
        case "working": return Theme.accent(scheme)
        default: return Theme.muted(scheme)
        }
    }

    private func statusBackground(_ status: String) -> Color {
        switch status {
        case "done": return Theme.hex(0x0E9F6E).opacity(0.14)
        case "failed": return Theme.danger.opacity(0.14)
        case "working": return Theme.accent(scheme).opacity(0.14)
        default: return Theme.card2(scheme)
        }
    }
}


/// Block reminder settings: the start reminder, and the optional 5-minute warning.
struct ReminderSettings: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var reminders = BlockReminders.shared

    var body: some View {
        VStack(spacing: 0) {
            row(title: "Remind me when a block starts",
                detail: reminders.authorized ? "A Mac notification, and a strip inside the app." : "Allow notifications when macOS asks; then it works with the app closed.",
                on: reminders.startsOn) { reminders.startsOn.toggle() }
            Divider().overlay(Theme.line(scheme))
            row(title: "5-minute warning",
                detail: "A second reminder five minutes before a block starts.",
                on: reminders.warningOn) { reminders.warningOn.toggle() }
        }
        .padding(.horizontal, 14)
        .card(radius: Theme.rLG)
    }

    private func row(title: String, detail: String, on: Bool, toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text(scheme))
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.muted(scheme))
            }
            Spacer(minLength: 0)
            Button(action: toggle) {
                Text(on ? "On" : "Off")
                    .font(.system(size: 12.5, weight: .bold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(on ? Theme.accentSoft(scheme) : Theme.card2(scheme))
                    .foregroundStyle(on ? Theme.accent(scheme) : Theme.muted(scheme))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 12)
    }
}
