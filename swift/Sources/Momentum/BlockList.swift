import SwiftUI

// Blocks are the plan and tasks are the work. Today and Tasks read both, so a
// day full of blocks never looks empty.

enum BlockPhase: Equatable {
    case done, missed, running, past, planned
}

func blockMins(_ value: String?) -> Int? {
    guard let value, !value.isEmpty else { return nil }
    let bits = value.split(separator: ":")
    guard let first = bits.first, let h = Int(first) else { return nil }
    let m = bits.count > 1 ? (Int(bits[1]) ?? 0) : 0
    return h * 60 + m
}

func clockMinutes(_ date: Date = Date()) -> Int {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
}

func minutesLabel(_ mins: Int) -> String {
    if mins <= 0 { return "0m" }
    if mins % 60 == 0 { return "\(mins / 60)h" }
    return "\(mins / 60)h \(mins % 60)m"
}

/// done and missed come from the server; running and past come from the clock.
/// The clock is the Store's per-second `now`, so a view that reads these phases is
/// redrawn every second and a block starts or ends on screen at the minute it does.
func blockPhase(_ block: PlanBlock, today: String, now: Int = clockMinutes()) -> BlockPhase {
    if block.status == "done" || block.result == "done" { return .done }
    if block.result == "missed" { return .missed }
    if block.day < today { return .missed }
    guard let start = blockMins(block.start_time) else { return .planned }
    let end = blockMins(block.end_time) ?? start + 30
    guard block.day == today else { return .planned }
    if now >= start && now < end { return .running }
    if now >= end { return .past }
    return .planned
}

func blockLength(_ block: PlanBlock) -> Int {
    guard let start = blockMins(block.start_time) else { return 30 }
    let end = blockMins(block.end_time) ?? start + 30
    return max(15, end - start)
}

func blockWindow(_ block: PlanBlock, today: String) -> String {
    let window = "\(block.start_time ?? "--")\(block.end_time.map { "–" + $0 } ?? "")"
    if block.day == today { return window }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.timeZone = TimeZone(identifier: "UTC")
    guard let date = formatter.date(from: block.day) else { return window }
    return date.formatted(.dateTime.weekday(.abbreviated)) + " " + window
}

/// A recurring block repeats all week; the list he works from only needs the next
/// one. Week still shows the whole series, where it belongs.
func nextOccurrences(_ blocks: [PlanBlock], today: String, keepDone: Bool = false) -> [PlanBlock] {
    var series: [String: [PlanBlock]] = [:]
    var singles: [PlanBlock] = []
    for block in blocks {
        if let id = block.series_id, !id.isEmpty {
            series[id, default: []].append(block)
        } else {
            singles.append(block)
        }
    }
    var out = singles
    for list in series.values {
        let sorted = list.sorted { ($0.day, $0.start_time ?? "") < ($1.day, $1.start_time ?? "") }
        if let next = sorted.first(where: {
            let phase = blockPhase($0, today: today)
            return phase == .running || phase == .planned
        }) {
            out.append(next)
        }
        if keepDone {
            out.append(contentsOf: sorted.filter { blockPhase($0, today: today) == .done })
        }
    }
    return out.sorted { ($0.day, $0.start_time ?? "") < ($1.day, $1.start_time ?? "") }
}

/// The same work can exist twice: a block he planned and a task he made with the
/// same name. One row is enough, so a task a block already speaks for is not
/// listed again.
func workKey(_ title: String?) -> String {
    guard let title else { return "" }
    return title
        .lowercased()
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .map(String.init)
        .filter { !["the", "a", "an"].contains($0) }
        .joined(separator: " ")
}

func representedTaskIds(_ blocks: [PlanBlock], tasks: [TaskItem], today: String) -> Set<String> {
    var ids = Set<String>()
    var keys = Set<String>()
    for block in blocks {
        let phase = blockPhase(block, today: today)
        if let taskId = block.task_id, phase == .planned || phase == .running || phase == .done {
            ids.insert(taskId)
        }
        if block.task_id == nil, phase == .planned || phase == .running {
            let key = workKey(block.label)
            if !key.isEmpty { keys.insert(key) }
        }
    }
    for task in tasks where keys.contains(workKey(task.title)) {
        ids.insert(task.id)
    }
    return ids
}

/// A block shown where tasks are shown: same card, a plan marker instead of a check.
struct BlockCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    var block: PlanBlock
    var today: String

    private var phase: BlockPhase { blockPhase(block, today: today) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(phase == .running || phase == .done ? Theme.success : Theme.accentSoft(scheme))
                    .frame(width: 22, height: 22)
                if phase == .done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.white)
                } else if phase == .running {
                    Circle().fill(Color.white).frame(width: 7, height: 7)
                }
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 7) {
                Text(block.label ?? "Block")
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.text(scheme))
                    .strikethrough(phase == .done, color: Theme.muted(scheme))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Chip(text: blockWindow(block, today: today), tone: .time)
                    if let project = store.projectName(block.project_id) {
                        Chip(text: project)
                    }
                    badge
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            action
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.rLG, flat: phase == .done)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rLG, style: .continuous)
                .stroke(phase == .running ? Theme.success : .clear, lineWidth: 2)
        )
    }

    @ViewBuilder private var badge: some View {
        switch phase {
        case .running: Chip(text: "Running", tone: .ok)
        case .done: Chip(text: "Done", tone: .ok)
        case .missed: Chip(text: "Missed", tone: .danger)
        case .past: Chip(text: "Passed")
        case .planned: EmptyView()
        }
    }

    @ViewBuilder private var action: some View {
        if phase == .done {
            EmptyView()
        } else if phase == .running {
            Button("Finish") { Task { await store.finishBlock(block) } }
                .buttonStyle(SoftBtn(small: true))
        } else {
            Button {
                Task { await store.startBlock(block) }
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.accent(scheme))
                    .frame(width: 34, height: 34)
                    .background(Theme.accentSoft(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Start this block")
        }
    }
}

/// The block covering right now, with its window and how long is left.
struct BlockNowCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    var block: PlanBlock

    var body: some View {
        let end = blockMins(block.end_time)
        let left = end.map { $0 - clockMinutes(store.now) } ?? 0
        HStack(spacing: 0) {
            Rectangle().fill(Theme.success).frame(width: 5)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text("RUNNING NOW")
                        .font(.system(size: 12, weight: .heavy))
                        .tracking(1.2)
                        .foregroundStyle(Theme.success)
                    Spacer(minLength: 0)
                    if left > 0 {
                        Text("\(minutesLabel(left)) left")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.success)
                    }
                }
                Text(block.label ?? "Block")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.36)
                    .foregroundStyle(Theme.text(scheme))
                    .padding(.top, 8)
                Text(meta)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted(scheme))
                    .padding(.top, 2)
                HStack(spacing: 8) {
                    Button("Finish it") { Task { await store.finishBlock(block) } }
                        .buttonStyle(FilledBtn(small: true))
                    if block.task_id == nil {
                        Button("Start tracking") { Task { await store.startBlock(block) } }
                            .buttonStyle(SoftBtn(small: true))
                    }
                }
                .padding(.top, 14)
            }
            .padding(.leading, 17)
            .padding(.trailing, 22)
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card(scheme))
        .clipShape(RoundedRectangle(cornerRadius: Theme.rLG, style: .continuous))
        .shadow(color: Theme.hex(0x10204A).opacity(0.08), radius: 15, x: 0, y: 8)
    }

    private var meta: String {
        let project = store.projectName(block.project_id)
        let window = "\(block.start_time ?? "")\(block.end_time.map { "-" + $0 } ?? "")"
        return project.map { "\($0) · \(window)" } ?? window
    }
}
