import XCTest
@testable import Dodo

final class AgeLabelTests: XCTestCase {
    func testSteps() {
        let cases = [(4, "4D"), (13, "13D"), (14, "2W"), (59, "8W"), (60, "2M"), (222, "7M"), (364, "12M"), (365, "1Y"), (613, "1Y"), (800, "2Y")]
        for (days, label) in cases { XCTAssertEqual(Todo.ageLabel(days), label, "\(days)") }
    }
}
