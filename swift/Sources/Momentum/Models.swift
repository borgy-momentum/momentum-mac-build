import Foundation

struct User: Codable, Identifiable {
    let id: String
    var email: String
    var name: String?
    var emoji: String?
    var xp: Int
    var streak_days: Int
    var level: Int
    var xp_into_level: Int
    var xp_for_next: Int
    var debt_blocks: Int?
    var pledge_streak: Int?
}

struct TaskItem: Codable, Identifiable {
    let id: String
    var title: String
    var state: String
    var project_id: String?
    var notes: String?
    var minutes: Int?
    var started_at: String?
    var ended_at: String?
    var due_at: String?
    var capture: Int?
    /// What his own history says this task takes, when the server has an answer.
    var learned_minutes: Int?
    var learned_source: String?
    var learned_samples: Int?
}

struct Project: Codable, Identifiable {
    let id: String
    var name: String
    var emoji: String
    var color: String
}

struct LogEntry: Codable, Identifiable {
    let id: String
    var summary: String
    var minutes: Int?
    var created_at: String
}

struct PlanBlock: Codable, Identifiable {
    let id: String
    var day: String
    var project_id: String?
    var label: String?
    var start_time: String?
    var end_time: String?
    var result: String
    var note: String?
    var repeat_kind: String?
    var repeat_days: String?
    var series_id: String?
    /// The task this block started, when he started it. One piece of work in two
    /// records: finishing the task closes the block.
    var task_id: String? = nil
    var status: String? = nil
}

struct Week: Codable {
    var week_start: String?
    var blocks: [PlanBlock]?
    var done_blocks: Int?
    var planned_blocks: Int?
    var missed_blocks: Int?
    var done_tasks: Int?
    var done_minutes: Int?
    var days_left: Int?
}

struct Stats: Codable {
    var done_today: Int
    var minutes_today: Int
    var open_count: Int
    var doing_count: Int
    var today: String
}

struct AppState: Codable {
    var user: User
    var tasks: [TaskItem]
    var projects: [Project]
    var log: [LogEntry]
    var week: Week?
    var stats: Stats
    /// The server's clock in his timezone, so reminders land on the right minute
    /// even when the Mac is set to another one.
    var now_day: String? = nil
    var now_minutes: Int? = nil
    var timezone: String? = nil
    /// His own timings, keyed by title and by category. Offered, never applied.
    var learned: Learned? = nil
}

struct Celebration: Codable {
    var xp_gained: Int
    var xp_total: Int
    var level: Int
    var level_up: Bool
    var streak_days: Int
    var done_today: Int
    var first_of_day: Bool
}

struct FinishResult: Codable {
    var task: TaskItem
    var celebration: Celebration
}
