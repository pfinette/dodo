import AppKit
import SwiftUI
import XCTest
@testable import Dodo

// Presses real keys in the list and drags rows, against a real core on a temp database.
// Needs `cargo build` first.

@MainActor
final class RankTests: XCTestCase {
    private func wait(_ what: @autoclosure () -> String, _ ok: () -> Bool) async throws {
        for _ in 0..<200 {
            if ok() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("timed out: \(what())")
    }

    func testKeysAndDragsRankToday() async throws {
        let bin = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../target/debug/dodo").standardized.path
        guard FileManager.default.isExecutableFile(atPath: bin) else { throw XCTSkip("run cargo build first") }

        // The store reads these when it is first used, and no other test uses it.
        setenv("DODO_BIN", bin, 1)
        setenv("DODO_DB", NSTemporaryDirectory() + "dodo-rank-\(UUID().uuidString)/dodo.db", 1)
        setenv("DODO_AGENDA", "/nonexistent", 1)
        setenv("DODO_NO_FETCH", "1", 1)
        let store = Store.shared
        try await wait("core") { Bus.shared.online }

        // The sidebar leaves out Logbook and Trash, so the palette has to reach them.
        let palette = PaletteModel()
        palette.reset(commandsFirst: true)
        for name in ["Today", "Anytime", "Scheduled", "GYSHIDO", "Logbook", "Trash"] {
            XCTAssertEqual(palette.items.filter { $0.title == "Go to \(name)" }.count, 1, name)
        }

        for t in ["A", "B", "C", "D"] { try await Bus.shared.write("todo.add", ["text": t, "date": "today"]) }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ListView(store: store))
        func table(_ v: NSView?) -> KeyTable? { v as? KeyTable ?? v?.subviews.lazy.compactMap { table($0) }.first }
        try await wait("table") { window.layoutIfNeeded(); return table(window.contentView) != nil }
        let list = try XCTUnwrap(table(window.contentView))

        /// "1B 3A / C D", with the ranked todos before the slash.
        func shown() -> String {
            var ranked: [String] = [], tray: [String] = []
            for r in store.rows {
                guard case .todo(let t, let slot, let next, let done, _) = r else { continue }
                if let slot { ranked.append((done ? "x" : "\(slot)") + t.title + (next ? "!" : "")) } else { tray.append(t.title) }
            }
            return ranked.joined(separator: " ") + " / " + tray.joined(separator: " ")
        }
        func selected() -> String { store.selectedTodos.map(\.title).joined() }
        func row(_ title: String) -> Int {
            store.rows.firstIndex { if case .todo(let t, _, _, _, _) = $0 { return t.title == title } else { return false } } ?? -1
        }
        func press(_ key: String) {
            list.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
        }
        func expect(_ want: String, selected sel: String? = nil, line: UInt = #line) async throws {
            try await wait("\(want), got \(shown())") { shown() == want }
            if let sel { XCTAssertEqual(selected(), sel, line: line) }
        }
        try await expect(" / A B C D")

        // The cursor waits on the next todo in the tray.
        store.selection = [store.rows[row("A")].selectableID!]
        press("3")
        try await expect("3A! / B C D", selected: "B")
        press("1")
        try await expect("1B! 3A / C D", selected: "C")
        press("1")
        try await expect("1C! 2B 3A / D", selected: "D")

        // A ranked todo keeps the cursor. Its own number, or 0, takes it off.
        store.selection = [store.rows[row("A")].selectableID!]
        press("1")
        try await expect("1A! 2C 3B / D", selected: "A")
        press("1")
        try await expect("2C! 3B / A D", selected: "A")
        XCTAssertEqual(store.rankHint, "1 to 6 ranks it")

        // Finishing the first moves the highlighter on, and the number is free again.
        store.selection = [store.rows[row("C")].selectableID!]
        store.complete()
        try await expect("xC 3B! / A D")

        // A drag onto a ranked todo takes its number, under the last it adds one, and into the tray it ends.
        let c = try XCTUnwrap(list.dataSource as? ListView.Coordinator)
        func drag(_ title: String, above i: Int) -> Bool {
            let info = Drag(c.tableView(list, pasteboardWriterForRow: row(title)), list)
            guard c.tableView(list, validateDrop: info, proposedRow: i, proposedDropOperation: .above) == .move else { return false }
            return c.tableView(list, acceptDrop: info, row: i, dropOperation: .above)
        }
        XCTAssertTrue(drag("D", above: row("B")))
        try await expect("xC 3D! 4B / A")
        XCTAssertFalse(drag("D", above: row("B")))
        XCTAssertTrue(drag("A", above: row("B") + 1))
        try await expect("xC 3D! 4B 5A / ")
        store.setRank([store.rows[row("B")].selectableID!], nil)
        try await expect("xC 3D! 5A / B")
        XCTAssertFalse(drag("B", above: store.rows.count))
        XCTAssertTrue(drag("D", above: store.rows.count))
        try await expect("xC 5A! / B D")

        // On the GYSHIDO page a project dropped on another takes its place.
        for p in ["One", "Two", "Three"] { try await Bus.shared.write("project.add", ["name": p]) }
        store.current = .projects
        let order = { store.projects.map(\.name).joined(separator: " ") }
        try await wait(order()) { order() == "One Two Three" }
        let page = NSHostingView(rootView: ProjectsPage(store: store).frame(width: 640, height: 600))
        window.contentView = page
        window.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 200_000_000)
        func drops(_ v: NSView) -> [NSView] { (v.registeredDraggedTypes.isEmpty ? [] : [v]) + v.subviews.flatMap(drops) }
        let top = try XCTUnwrap(drops(page).max { $0.frame.height < $1.frame.height })
        let info = Drag(store.projects[2].id as NSString, page, at: top.convert(NSPoint(x: 300, y: 30), to: nil))
        XCTAssertNotEqual(top.draggingEntered(info), [])
        XCTAssertTrue(top.prepareForDragOperation(info) && top.performDragOperation(info))
        try await wait(order()) { order() == "Three One Two" }
        XCTAssertFalse(store.moveProject(store.projects[0].id, to: 0))
        XCTAssertFalse(store.moveProject("a dropped todo", to: 0))
    }

    func testTheVerbSplitsFromTheName() {
        func parts(_ name: String) -> String {
            let p = Project(id: "", name: name, outcome: "").parts
            return p.verb + "|" + p.word
        }
        for want in ["Finish the|book", "Learn to|sail", "Go to the|gym", "Ship|website", "Clear out the|boat shed", "|Sail", "Write a|letter to Bob",
                     "Fix|the", "|"] {
            XCTAssertEqual(parts(want.split(separator: "|").joined(separator: " ")), want)
        }
        XCTAssertEqual(parts(" Finish the book. "), "Finish the|book")
    }
}

/// As much of a drag as the list looks at.
@MainActor
private final class Drag: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: .init("dodo-rank-test"))
    let draggingSource: Any?
    let draggingLocation: NSPoint
    init(_ item: NSPasteboardWriting?, _ source: Any, at point: NSPoint = .zero) {
        draggingSource = source
        draggingLocation = point
        super.init()
        draggingPasteboard.clearContents()
        if let item { draggingPasteboard.writeObjects([item]) }
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSequenceNumber: Int { 0 }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
