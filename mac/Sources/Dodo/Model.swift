import Foundation

// Codable mirrors of the shapes in docs/protocol.md. Keys arrive snake_case and decode to camelCase.

struct Series: Codable, Hashable {
    let id: String
    let rule: String
    let mode: String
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
    let modifiedAt: Int64
    let completedAt: Int64?
    let deletedAt: Int64?
    let ageDays: Int
    let overdueDays: Int
    let carried: Int

    var isDone: Bool { state == "done" }

    /// "9D" up to two weeks, then "7W", "4M" from two months and "1Y" from a year.
    var ageLabel: String { Todo.ageLabel(ageDays) }

    static func ageLabel(_ days: Int) -> String {
        switch days {
        case ..<14: "\(days)D"
        case ..<60: "\(days / 7)W"
        case ..<365: "\(days / 30)M"
        default: "\(days / 365)Y"
        }
    }
}

struct PlanItem: Codable, Hashable {
    let rank: Int
    let todo: Todo
}

struct ViewResult: Codable {
    let name: String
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
    let longest: Int
}

struct Plan: Codable {
    let date: String
    let items: [PlanItem]
}

struct CandidateGroup: Codable {
    let key: String
    let todos: [Todo]
}

struct Candidates: Codable {
    let date: String
    let groups: [CandidateGroup]
}

struct Tag: Codable, Hashable, Identifiable {
    let name: String
    let letter: String?
    let pinned: Bool
    let sort: Int
    let count: Int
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

struct Counts: Codable {
    let inbox: Int
    let today: Int
    let overdue: Int
    let scheduled: Int
    let anytime: Int
    let waiting: Int
    let untagged: Int
    let notes: Int
    let planDone: Int
    let planTotal: Int
    let tags: [String: Int]
}

struct Span: Codable, Hashable {
    let start: Int
    let end: Int
    let kind: String
}

struct ParsedRepeat: Codable, Hashable {
    let rule: String
    let mode: String
    let text: String
}

struct ParseResult: Codable {
    let title: String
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
