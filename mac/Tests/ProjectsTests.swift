import XCTest
@testable import Dodo

@MainActor
final class ProjectsTests: XCTestCase {
    /// 1, 2, 3, 0 and Return act on the selected card, but never while an editor is open or once the card is boxed.
    func testKeysActOnlyOnACardOnTheTable() {
        func card(_ zone: String) -> Project {
            Project(id: "a", name: "A", outcome: "", color: "navy", zone: zone, movedAt: 0, idleDays: 0, played: [], ended: nil, finished: nil, epitaph: "")
        }
        let model = ProjectsModel()
        model.show([card("today")])
        model.selection = "a"
        XCTAssertEqual(model.target, "a")

        model.editing = "a"
        XCTAssertNil(model.target)
        model.editing = nil
        model.adding = true
        XCTAssertNil(model.target)
        model.adding = false

        for gone in [[card("box")], []] {
            model.selection = "a"
            model.editing = "a"
            model.show(gone)
            XCTAssertNil(model.selection)
            XCTAssertFalse(model.typing)
        }
    }
}
