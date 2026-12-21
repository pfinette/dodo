import Foundation

// Codable mirrors of the shapes in docs/protocol.md. Keys arrive snake_case and decode to camelCase.

struct Series: Codable, Hashable {
    let text: String
    let active: Bool
}

struct Todo: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let notes: String
    let date: String?
    let state: String
    let tags: [String]
    let series: Series?
    let source: String
    let createdAt: Int64
    let completedAt: Int64?
    let ageDays: Int
    let overdueDays: Int

    var isDone: Bool { state == "done" }

    /// The one fact a row shows at its right edge. `late` darkens it.
    func fact(done: Bool, time: String?) -> (text: String, late: Bool)? {
        if done { return time.map { ($0, false) } }
        if overdueDays > 0 { return ("\(Self.count(overdueDays, "day")) late", true) }
        if state == "waiting" {
            if let date { return ("back \(Dates.short(date))", false) }
            return ageDays > 0 ? (ageLabel, false) : nil
        }
        if let time { return (time, false) }

        // Age flags undecided todos. A dated or repeating todo is decided, and late covers a missed one.
        return ageDays > 3 && date == nil && series == nil ? (ageLabel, false) : nil
    }

    /// "9 days" up to two weeks, then "7 weeks", "4 months" from two months and "1 year" from a year.
    var ageLabel: String { Self.ageLabel(ageDays) }

    static func ageLabel(_ days: Int) -> String {
        switch days {
        case ..<14: count(days, "day")
        case ..<60: count(days / 7, "week")
        case ..<365: count(days / 30, "month")
        default: count(days / 365, "year")
        }
    }

    private static func count(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
}

struct PlanItem: Codable, Hashable {
    /// 1 to 6, or 0 once the todo is done.
    let rank: Int
    let todo: Todo
}

struct ViewResult: Codable {
    let todos: [Todo]
    let plan: [PlanItem]?
}

/// A day's meetings, in minutes since midnight.
struct Agenda: Codable, Hashable {
    struct Event: Codable, Hashable {
        let title: String
        let start: Int
        let end: Int
        let routine: Bool
        let url: String?
    }

    let date: String
    let events: [Event]
    let open: Int
}

struct Tag: Codable, Hashable, Identifiable {
    let name: String
    let letter: String?
    let pinned: Bool
    let sort: Int
    var id: String { name }
}

struct Note: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let body: String
    let tags: [String]
    let pinned: Bool
    let archived: Bool
    let createdAt: Int64
    let modifiedAt: Int64
}

/// A line of the GYSHIDO list. `outcome` is what done looks like.
struct Project: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let outcome: String
}

/// The two piles to empty. The core counts more, for the CLI.
struct Counts: Codable {
    let inbox: Int
    let untagged: Int
}

struct Span: Codable, Hashable {
    let start: Int
    let end: Int
    let kind: String
}

struct ParsedRepeat: Codable, Hashable {
    let text: String
}

struct ParseResult: Codable {
    let date: String?
    let tags: [String]
    let `repeat`: ParsedRepeat?
    let url: String?
    let waiting: Bool
    let spans: [Span]
}

struct SearchResult: Codable {
    let todos: [Todo]
    let notes: [Note]
}
