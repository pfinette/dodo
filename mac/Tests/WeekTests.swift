import XCTest
@testable import Dodo

@MainActor
final class WeekTests: XCTestCase {
    func testDates() {
        let week = ["2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28", "2026-11-29"]
        for d in week { XCTAssertEqual(Dates.week(of: d, plus: 0), week, d) }
        XCTAssertEqual(Dates.week(of: "2026-11-24", plus: 1).first, "2026-11-30")
        XCTAssertEqual(Dates.week(of: "2027-01-01", plus: -1).first, "2026-12-21")
        XCTAssertTrue(Dates.span("2001-11-19", "2001-11-25").hasPrefix("19 to 25 November"))
        XCTAssertTrue(Dates.span("2001-11-26", "2001-12-02").hasPrefix("26 November to 2 December"))
    }

    /// Late todos sit in today, a planned todo shows once, and a past day holds only finished ones.
    func testDay() {
        func todo(_ id: String, _ date: String?, doneOn: String? = nil) -> Todo {
            let at = doneOn.flatMap { Dates.iso.date(from: $0) }.map { Int64($0.timeIntervalSince1970 + 43200) * 1000 }
            return Todo(id: id, title: "", notes: "", date: date, state: at == nil ? "open" : "done", tags: [], series: nil, source: "pascal",
                        createdAt: 0, modifiedAt: 0, completedAt: at, deletedAt: nil, ageDays: 0, overdueDays: 0, carried: 0)
        }
        let finished = todo("a", nil, doneOn: "2026-11-24")
        let plan = [PlanItem(rank: 1, todo: finished), PlanItem(rank: 2, todo: todo("b", "2026-11-26"))]
        let dated = [todo("b", "2026-11-26"), todo("late", "2026-11-20"), todo("c", "2026-11-24"), todo("d", "2026-11-25")]
        let done = [finished, todo("e", nil, doneOn: "2026-11-23")]
        func day(_ date: String, plan: [PlanItem] = []) -> WeekModel.Day {
            WeekModel.day(date, today: "2026-11-24", plan: plan, dated: dated, done: done)
        }

        let today = day("2026-11-24", plan: plan)
        XCTAssertEqual(today.done.map(\.id), ["a"])
        XCTAssertEqual(today.steps.map(\.todo.id), ["b"])
        XCTAssertEqual(today.todos.map(\.id), ["late", "c"])

        let past = day("2026-11-23")
        XCTAssertEqual(past.done.map(\.id), ["e"])
        XCTAssertTrue(past.steps.isEmpty && past.todos.isEmpty)
        XCTAssertEqual(day("2026-11-25").todos.map(\.id), ["d"])
    }
}
