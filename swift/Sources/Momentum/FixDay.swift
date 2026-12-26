import SwiftUI

/// What "Fix my day" proposes: each unfinished task and the free slot it would
/// land in. Nothing is written until he accepts the list.
struct FixMove: Codable, Identifiable, Hashable {
    var task_id: String?
    var project_id: String?
    var title: String
    var day: String
    var start_time: String
    var end_time: String
    var minutes: Int?
    /// history, project or estimate: where the length of this row came from.
    var duration_source: String?
    var duration_samples: Int?

    var id: String { "\(task_id ?? title)-\(day)-\(start_time)" }
}

struct FixUnplaced: Codable, Identifiable, Hashable {
    var title: String
    var id: String { title }
}

struct FixPlan: Codable {
    var moves: [FixMove]
    var unplaced: [FixUnplaced]?
}

/// Identifiable wrapper so a sheet can be driven by an optional plan.
struct FixPlanBox: Identifiable {
    let id = UUID()
    let plan: FixPlan
}

enum FixDay {
    /// The plan grouped by day, in order, so the sheet reads like his week.
    static func byDay(_ moves: [FixMove]) -> [(day: String, moves: [FixMove])] {
        var order: [String] = []
        var groups: [String: [FixMove]] = [:]
        for m in moves {
            if groups[m.day] == nil { order.append(m.day) }
            groups[m.day, default: []].append(m)
        }
        return order.sorted().map { ($0, groups[$0] ?? []) }
    }

    static func summary(_ plan: FixPlan) -> String {
        let n = plan.moves.count
        if n == 0 { return "Nothing to move. Everything left already sits in a free slot." }
        return "\(n) unfinished task\(n == 1 ? "" : "s") would move into the next free slots. Nothing is saved until you accept."
    }

    static func dayLabel(_ day: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        guard let date = f.date(from: day) else { return day }
        let out = DateFormatter()
        out.dateFormat = "EEEE, MMM d"
        out.timeZone = TimeZone(identifier: "UTC")
        return out.string(from: date)
    }
}

/// The preview sheet. Same shape as the web one: what would move, where to, and
/// nothing happens until he presses the button.
struct FixDaySheet: View {
    @Environment(\.colorScheme) private var scheme
    var plan: FixPlan
    var projects: [Project] = []
    var onCancel: () -> Void
    var onApply: () -> Void

    private func project(_ id: String?) -> Project? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    private var groups: [(day: String, moves: [FixMove])] { FixDay.byDay(plan.moves) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Fix my day")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text(scheme))
            Text(FixDay.summary(plan))
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted(scheme))
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups, id: \.day) { group in
                        Text(FixDay.dayLabel(group.day))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.text(scheme))
                            .padding(.top, 10)
                        ForEach(group.moves) { move in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(move.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.text(scheme))
                                        .lineLimit(2)
                                    HStack(spacing: 8) {
                                        Chip(text: "\(move.start_time)–\(move.end_time)", tone: .time)
                                        if let minutes = move.minutes {
                                            Chip(text: "\(minutes) min")
                                        }
                                        if let label = Learn.sourceLabel(move.duration_source, samples: move.duration_samples) {
                                            Chip(text: label)
                                        }
                                        if let p = project(move.project_id) {
                                            Chip(text: "\(p.emoji) \(p.name)")
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card(radius: Theme.rMD)
                        }
                    }
                    if let unplaced = plan.unplaced, !unplaced.isEmpty {
                        Text("Could not place in the next two weeks: \(unplaced.map { $0.title }.joined(separator: ", "))")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxHeight: 420)

            HStack(spacing: 12) {
                Button(action: onCancel) {
                    Text("Not now")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: Theme.rMD).fill(Theme.card2(scheme)))

                Button(action: onApply) {
                    Text(plan.moves.isEmpty ? "Close" : "Move \(plan.moves.count) task\(plan.moves.count == 1 ? "" : "s")")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: Theme.rMD).fill(Theme.accent(scheme)))
            }
            .padding(.top, 16)
        }
        .padding(24)
        .frame(width: 620)
        .background(Theme.bg(scheme))
    }
}
