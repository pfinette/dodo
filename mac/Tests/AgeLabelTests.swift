import XCTest
@testable import Dodo

final class AgeLabelTests: XCTestCase {
    func testSteps() {
        let cases = [(1, "1 day"), (13, "13 days"), (14, "2 weeks"), (59, "8 weeks"), (60, "2 months"), (364, "12 months"), (365, "1 year"), (800, "2 years")]
        for (days, label) in cases { XCTAssertEqual(Todo.ageLabel(days), label, "\(days)") }
    }

    /// The one fact a row shows: late beats everything, and a done todo shows only its time.
    func testFact() {
        func fact(_ state: String = "open", date: String? = nil, age: Int = 0, late: Int = 0, carried: Int = 0, done: Bool = false) -> String? {
            Todo(id: "a", title: "", notes: "", date: date, state: state, tags: [], series: nil, source: "pascal", createdAt: 0, modifiedAt: 0,
                 completedAt: nil, deletedAt: nil, ageDays: age, overdueDays: late, carried: carried).fact(done: done, time: nil)?.text
        }
        XCTAssertEqual(fact(age: 40, late: 1, carried: 2), "1 day late")
        XCTAssertEqual(fact(late: 12), "12 days late")
        XCTAssertEqual(fact(carried: 1), "carried once")
        XCTAssertEqual(fact(carried: 3), "carried 3×")
        XCTAssertEqual(fact("waiting", date: "2001-01-04"), "back Thu 4 Jan 2001")
        XCTAssertEqual(fact("waiting", age: 5), "5 days")
        XCTAssertNil(fact(age: 3))
        XCTAssertNil(fact(date: "2001-01-04", age: 40))
        XCTAssertNil(fact(late: 12, done: true))
    }

    /// The next meeting's name stays inside the day scale and off the pointer.
    @MainActor func testLabelX() {
        XCTAssertEqual(DayStrip.labelX(start: 200, size: 80, width: 500, pointer: 100), 200)
        XCTAssertEqual(DayStrip.labelX(start: 480, size: 80, width: 500, pointer: 100), 420)
        XCTAssertEqual(DayStrip.labelX(start: 200, size: 80, width: 500, pointer: 220), 226)
        XCTAssertEqual(DayStrip.labelX(start: 480, size: 80, width: 500, pointer: 440), 354)
    }
}
