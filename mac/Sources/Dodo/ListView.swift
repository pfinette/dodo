import AppKit
import SwiftUI

// NSTableView for the list: keys, multi-select and drag to rank (docs/plan.md §1.1).

extension NSPasteboard.PasteboardType {
    static let planStep = NSPasteboard.PasteboardType("dev.pascal.dodo.plan-step")
}

/// Selected rows draw a flat fill. The next plan step gets a lighter one.
final class RowBackground: NSTableRowView {
    var isNext = false { didSet { needsDisplay = true } }

    override func drawSelection(in dirtyRect: NSRect) {
        Theme.rowHi.setFill()
        bounds.fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isNext, !isSelected else { return }
        Theme.rowSel.setFill()
        bounds.fill()
    }
}

final class KeyTable: NSTableView {
    weak var store: Store?

    override var acceptsFirstResponder: Bool { true }

    // NSTableView only lets a click focus a text field in a selectable row. The detail and note
    // cards sit in rows that can't be selected, so without this their fields never take a click.
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window, !(w.firstResponder is NSTextView) else { return }
            w.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let store else { return super.keyDown(with: event) }
        let mods = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if mods.isEmpty {
            switch event.keyCode {
            case 36, 76: store.openDetail(); return
            case 51, 117: store.delete(); return
            case 53: if store.closeDetail() { return }
            default: break
            }

            // J and K replay as ↓ and ↑, so they move exactly as the arrows do.
            if let ch = event.charactersIgnoringModifiers, ch == "j" || ch == "k" {
                let down = ch == "j"
                let arrow = String(Character(UnicodeScalar(UInt16(down ? NSDownArrowFunctionKey : NSUpArrowFunctionKey))!))
                if let e = NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow, modifierFlags: [.numericPad, .function],
                                            timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
                                            characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: event.isARepeat,
                                            keyCode: down ? 125 : 126) {
                    return super.keyDown(with: e)
                }
            }
        } else if mods == .option {
            switch event.keyCode {
            case 126: store.movePlan(by: -1); return
            case 125: store.movePlan(by: 1); return
            default: break
            }
        }
        if mods.isEmpty || mods == .shift, !event.isARepeat,
           let ch = event.charactersIgnoringModifiers?.lowercased(), ch.count == 1, let c = ch.first, c.isLetter || c.isNumber,
           store.toggleTag(letter: ch) {
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if let store, window?.firstResponder === self, mods == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "k" {
            store.toggleWaiting()
            return true
        }
        guard let store, window?.firstResponder === self, mods == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "k": store.complete()
        case "t": store.setDate("today")
        case "z": store.undo()
        case "s":
            let row = selectedRowIndexes.first ?? 0
            let r = rect(ofRow: row)
            store.showReschedule(at: NSPoint(x: 80, y: r.maxY), in: self)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

struct ListView: NSViewRepresentable {
    @ObservedObject var store: Store

    func makeCoordinator() -> Coordinator { Coordinator(store) }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let table = KeyTable()
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("c"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.gridStyleMask = []
        table.allowsMultipleSelection = true
        table.focusRingType = .none
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = c
        table.delegate = c
        table.target = c
        table.doubleAction = #selector(Coordinator.doubleClicked)
        table.registerForDraggedTypes([.planStep])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.store = store
        c.table = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.apply()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let store: Store
        weak var table: KeyTable?
        private var rows: [Row] = []
        private var letters: [String: String] = [:]
        private var applying = false
        private var detailModel: DetailModel?
        private var detailView: NSHostingView<DetailHost>?
        private var noteModel: NoteModel?
        private var noteView: NSHostingView<NoteDetailHost>?
        private var detailHeight = Layout.detailHeight

        init(_ store: Store) { self.store = store }

        private func detailIndex(_ list: [Row]) -> Int? {
            list.firstIndex { if case .detail = $0 { return true } else if case .noteDetail = $0 { return true } else { return false } }
        }

        /// Pushes the store's rows and selection into the table.
        func apply() {
            guard let table else { return }
            let newRows = store.rows

            // A tag's own view doesn't repeat its box on every row.
            var newLetters = store.letters
            if case .tag(let t) = store.current { newLetters[t] = nil }
            let hadDetail = detailIndex(rows) != nil
            defer {
                // Closing the card hands the keys back to the list.
                if hadDetail, detailIndex(rows) == nil {
                    dropCards()
                    DispatchQueue.main.async { [weak table] in table?.window?.makeFirstResponder(table) }
                }
            }
            if newRows != rows, newLetters == letters, newRows.count == rows.count, patchInPlace(newRows) { return }
            let selected = Set(store.selection)
            if newRows != rows || newLetters != letters {
                let oldFirst = table.selectedRowIndexes.first
                let focus = cardFocus()
                rows = newRows
                letters = newLetters
                applying = true
                table.reloadData()
                var idx = IndexSet(rows.indices.filter { i in rows[i].selectableID.map(selected.contains) ?? false })
                if idx.isEmpty, !store.selection.isEmpty, let old = oldFirst, let near = nearestSelectable(to: old) {
                    idx = [near]
                }
                table.selectRowIndexes(idx, byExtendingSelection: false)
                applying = false
                publishSelection()

                // Layout puts the card back in the window, and then it can take its focus back.
                if let (view, range) = focus {
                    table.layoutSubtreeIfNeeded()
                    if view.window != nil, table.window?.makeFirstResponder(view) == true {
                        (table.window?.firstResponder as? NSTextView)?.setSelectedRange(range)
                    }
                }
            } else {
                let want = IndexSet(rows.indices.filter { rows[$0].selectableID.map(selected.contains) ?? false })
                if want != table.selectedRowIndexes {
                    applying = true
                    table.selectRowIndexes(want, byExtendingSelection: false)
                    applying = false
                    if let first = want.first { table.scrollRowToVisible(first) }
                }
            }
        }

        /// While a card is open, a refetch that keeps the row count reloads only the rows that changed.
        /// The card itself is updated through its model, so its focus and text survive.
        private func patchInPlace(_ new: [Row]) -> Bool {
            guard let table, let di = detailIndex(rows), detailIndex(new) == di else { return false }
            switch (rows[di], new[di]) {
            case (.detail(let old), .detail(let t)) where old.id == t.id: break
            case (.noteDetail(let old), .noteDetail(let n)) where old.id == n.id: break
            default: return false
            }
            let changed = IndexSet(rows.indices.filter { rows[$0] != new[$0] && $0 != di })
            rows = new
            if case .detail(let t) = new[di] { detailModel?.todo = t }
            if case .noteDetail(let n) = new[di] { noteModel?.note = n }
            applying = true
            if !changed.isEmpty {
                table.reloadData(forRowIndexes: changed, columnIndexes: [0])
                table.noteHeightOfRows(withIndexesChanged: changed)
            }
            applying = false
            return true
        }

        /// The open card's focused field and its selection. A full reload re-hosts the card, which
        /// drops its focus, so typing would stop mid-word when another process adds a todo.
        private func cardFocus() -> (NSView, NSRange)? {
            guard let host: NSView = detailView ?? noteView, let editor = table?.window?.firstResponder as? NSTextView else { return nil }

            // A field editor stands in for its text field.
            let view: NSView? = editor.isFieldEditor ? editor.delegate as? NSView : editor
            guard let view, view.isDescendant(of: host) else { return nil }
            return (view, editor.selectedRange())
        }

        private func nearestSelectable(to i: Int) -> Int? {
            let ok = rows.indices.filter { rows[$0].selectableID != nil }
            return ok.min { abs($0 - i) < abs($1 - i) }
        }

        private func publishSelection() {
            guard let table else { return }
            let ids = table.selectedRowIndexes.compactMap { rows[$0].selectableID }
            if ids != store.selection { DispatchQueue.main.async { self.store.selection = ids } }
        }

        @objc func doubleClicked() { store.openDetail() }

        // MARK: Data source and delegate

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            switch rows[row] {
            case .detail, .noteDetail: return detailHeight
            case .todo(let t, _, _, _, _, _) where t.id == store.detailID: return 1
            case .note(let n) where n.id == store.detailID: return 1
            case let r: return Layout.height(r)
            }
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].selectableID != nil }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let v = RowBackground()
            if case .todo(_, _, let next, _, _, _) = rows[row] { v.isNext = next }
            return v
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let r = rows[row]
            if case .detail(let todo) = r { return detailHost(for: todo) }
            if case .noteDetail(let note) = r { return noteHost(for: note) }
            if case .strip(let a) = r { return NSHostingView(rootView: DayStrip(agenda: a)) }
            let cell = RowCell()
            cell.row = r
            cell.letters = letters
            if case .noteHead = r { cell.onToggle = { [weak self] in self?.store.toggleArchived() } }
            if case .todo = r { cell.onToggle = { [weak self, weak tableView] in
                guard let self, let tableView else { return }
                // Clicking a box acts on that row alone.
                tableView.selectRowIndexes([row], byExtendingSelection: false)
                self.store.selection = [r.selectableID ?? ""]
                self.store.complete()
            } }
            return cell
        }

        /// Takes closed cards out of the window. A card's hidden ⌘K and ⌘S buttons stay live while its
        /// view is in the window, even in a row the table no longer shows.
        private func dropCards() {
            detailView?.removeFromSuperview()
            noteView?.removeFromSuperview()
            detailView = nil
            detailModel = nil
            noteView = nil
            noteModel = nil
        }

        /// One hosting view per open card. A full reload hands the same view back.
        private func detailHost(for todo: Todo) -> NSView {
            if let m = detailModel, m.todo.id == todo.id, let v = detailView {
                m.todo = todo
                return v
            }
            dropCards()
            detailHeight = Layout.detailHeight
            let m = DetailModel(todo)
            let v = NSHostingView(rootView: DetailHost(model: m, onHeight: { [weak self] h in self?.setDetailHeight(h) }))
            v.sizingOptions = []
            detailModel = m
            detailView = v
            return v
        }

        private func noteHost(for note: Note) -> NSView {
            if let m = noteModel, m.note.id == note.id, let v = noteView {
                m.note = note
                return v
            }
            dropCards()
            detailHeight = Layout.detailHeight
            let m = NoteModel(note)
            let v = NSHostingView(rootView: NoteDetailHost(model: m, onHeight: { [weak self] h in self?.setDetailHeight(h) }))
            v.sizingOptions = []
            noteModel = m
            noteView = v
            return v
        }

        private func setDetailHeight(_ h: CGFloat) {
            guard abs(h - detailHeight) > 0.5 else { return }
            detailHeight = h
            DispatchQueue.main.async { [weak self] in
                guard let self, let table = self.table, let i = self.detailIndex(self.rows) else { return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0
                    table.noteHeightOfRows(withIndexesChanged: [i])
                }
                table.scrollRowToVisible(i)
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            if !applying { publishSelection() }
        }

        // MARK: Drag to rank (Today plan only)

        private var planRange: ClosedRange<Int>? {
            let idx = rows.indices.filter { if case .todo(_, let s, _, _, _, _) = rows[$0] { return s != nil } else { return false } }
            guard let lo = idx.first, let hi = idx.last else { return nil }
            return lo...hi
        }

        private var planIDs: [String] {
            rows.compactMap { if case .todo(let t, let s, _, _, _, _) = $0, s != nil { return t.id } else { return nil } }
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard case .todo(let t, let slot, _, _, _, _) = rows[row], slot != nil else { return nil }
            let item = NSPasteboardItem()
            item.setString(t.id, forType: .planStep)
            return item
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            guard info.draggingSource as? NSTableView === tableView, let range = planRange else { return [] }
            tableView.setDropRow(min(max(row, range.lowerBound), range.upperBound + 1), dropOperation: .above)
            return .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            guard let range = planRange else { return false }
            let dragged = Set(info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: .planStep) } ?? [])
            var ids = planIDs

            // Count plan rows above the drop point. An open card sits among them and isn't one.
            let at = rows[range.lowerBound..<min(max(row, range.lowerBound), rows.count)]
                .filter { if case .todo(_, let s, _, _, _, _) = $0 { return s != nil } else { return false } }.count
            let movedBefore = ids.prefix(at).filter(dragged.contains).count
            let moved = ids.filter(dragged.contains)
            ids.removeAll(where: dragged.contains)
            ids.insert(contentsOf: moved, at: at - movedBefore)
            store.setPlanOrder(ids)
            return true
        }
    }
}
