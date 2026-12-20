import AppKit
import SwiftUI
import UserNotifications

/// Block reminders on the Mac: a native notification when a block starts, and an
/// optional one five minutes before. The Mac is the device that can remind him
/// with the app closed, so the scheduling lives here rather than in the browser.
@MainActor
final class BlockReminders: ObservableObject {
    static let shared = BlockReminders()

    /// Five minutes, on by default. He can turn the warning off in You.
    static let leadMinutes = 5
    private let leadKey = "momentum.reminder.lead"
    private let startKey = "momentum.reminder.start"

    @Published var warningOn: Bool {
        didSet { UserDefaults.standard.set(warningOn, forKey: leadKey) }
    }
    @Published var startsOn: Bool {
        didSet { UserDefaults.standard.set(startsOn, forKey: startKey) }
    }
    @Published var authorized = false
    /// The block that just started, shown as a strip inside the app too.
    @Published var startingNow: PlanBlock?

    private var scheduled: [String] = []

    init() {
        let defaults = UserDefaults.standard
        warningOn = defaults.object(forKey: leadKey) as? Bool ?? true
        startsOn = defaults.object(forKey: startKey) as? Bool ?? true
    }

    func askPermission() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        do {
            authorized = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            authorized = false
        }
    }

    /// Re-schedules today's reminders from the state the server just sent. Every
    /// call replaces the previous set, so a moved block moves its reminder.
    func sync(with state: AppState) {
        let center = UNUserNotificationCenter.current()
        if !scheduled.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: scheduled)
            scheduled = []
        }
        guard authorized else { return }
        guard let blocks = state.week?.blocks, let tzName = state.timezone,
              let zone = TimeZone(identifier: tzName) else { return }
        let today = state.now_day ?? ""
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = zone

        for block in blocks where block.day == today && block.result == "planned" {
            guard let start = formatter.date(from: "\(block.day) \(block.start_time ?? "")") else { continue }
            if startsOn {
                schedule(center, id: "block-\(block.id)-start", at: start,
                         title: "Starting now: \(block.label ?? "Block")",
                         body: "\(block.start_time ?? "")-\(block.end_time ?? "")")
            }
            if warningOn {
                let warn = start.addingTimeInterval(-Double(Self.leadMinutes) * 60)
                if warn > Date() {
                    schedule(center, id: "block-\(block.id)-lead", at: warn,
                             title: "In \(Self.leadMinutes) minutes: \(block.label ?? "Block")",
                             body: "Starts at \(block.start_time ?? "")")
                }
            }
        }
    }

    private func schedule(_ center: UNUserNotificationCenter, id: String, at date: Date,
                          title: String, body: String) {
        guard date.timeIntervalSinceNow > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        scheduled.append(id)
    }

    /// What is on screen right now, so a block that starts while he is looking at
    /// the app says so even if notifications are off.
    func markStarting(from state: AppState) {
        guard let blocks = state.week?.blocks, let today = state.now_day,
              let now = state.now_minutes else { return }
        let current = blocks.first { block in
            guard block.day == today, block.result == "planned" else { return false }
            guard let start = Self.minutes(block.start_time), let end = Self.minutes(block.end_time) else { return false }
            return now >= start && now < end && now - start < 5
        }
        if let current, startingNow?.id != current.id { startingNow = current }
    }

    static func minutes(_ hhmm: String?) -> Int? {
        guard let raw = hhmm else { return nil }
        let parts = raw.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }
}

/// The strip at the top of the window when a block has just started.
struct StartingNowStrip: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var reminders = BlockReminders.shared

    var body: some View {
        if let block = reminders.startingNow {
            HStack(spacing: 10) {
                Image(systemName: "bell.fill").font(.system(size: 13, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Starting now: \(block.label ?? "Block")")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("\(block.start_time ?? "")-\(block.end_time ?? "")")
                        .font(.system(size: 12))
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                Button("Dismiss") { reminders.startingNow = nil }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .bold))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.accent(scheme))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
        }
    }
}
