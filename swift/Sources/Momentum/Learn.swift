import Foundation

/// What his own finished work says a task really takes. The server computes it
/// (a title he has finished once, a category twice) and hands it over with the
/// state, so the app never guesses and never sets a number behind his back: it
/// offers the number and he takes it or leaves it.

struct LearnedEntry: Codable, Hashable {
    var minutes: Int
    var samples: Int?
}

struct Learned: Codable, Hashable {
    var by_title: [String: LearnedEntry]?
    var by_project: [String: LearnedEntry]?
}

struct LearnEstimate: Hashable {
    /// history: this exact task. project: his average for the category.
    var minutes: Int
    var source: String
    var samples: Int

    var isOwnTime: Bool { source == "history" }

    /// Where the number came from, in his words, short enough for a chip.
    var sourceLabel: String {
        switch source {
        case "history": return "your own time"
        case "project": return "this category"
        default: return "estimate"
        }
    }

    /// The full sentence under the "How long" row.
    var sentence: String {
        let finishes = "\(samples) finish\(samples == 1 ? "" : "es")"
        switch source {
        case "history":
            return "Your own time: \(minutes) min on this task (\(finishes))."
        case "project":
            return "This category usually takes you \(minutes) min (\(finishes))."
        default:
            return "No history yet, so this one is a guess."
        }
    }
}

enum Learn {
    /// The server keys its title history on the lowercased, trimmed title.
    static func key(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func clamp(_ minutes: Int) -> Int { max(15, min(minutes, 120)) }

    /// His history for a task he is about to write: the exact title first, then
    /// the category. nil means there is nothing to offer.
    static func estimate(title: String, projectID: String?, learned: Learned?) -> LearnEstimate? {
        guard let learned else { return nil }
        let k = key(title)
        if !k.isEmpty, let own = learned.by_title?[k] {
            return LearnEstimate(minutes: clamp(own.minutes), source: "history", samples: own.samples ?? 1)
        }
        if let pid = projectID, let proj = learned.by_project?[pid] {
            return LearnEstimate(minutes: clamp(proj.minutes), source: "project", samples: proj.samples ?? 2)
        }
        return nil
    }

    /// What a plan row's duration came from. The server sends the source with
    /// each move; this turns it into the same words the add sheet uses.
    static func sourceLabel(_ source: String?, samples: Int?) -> String? {
        guard let source else { return nil }
        switch source {
        case "history":
            let n = samples ?? 1
            return "your own time · \(n) finish\(n == 1 ? "" : "es")"
        case "project":
            let n = samples ?? 2
            return "this category · \(n) finishes"
        case "estimate":
            return "estimate"
        default:
            return nil
        }
    }
}
