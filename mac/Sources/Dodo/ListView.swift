import AppKit
import SwiftUI

// NSTableView for the list: keys, multi-select and drag to rank (docs/plan.md §1.1).

extension NSPasteboard.PasteboardType {
    static let todo = NSPasteboard.PasteboardType("dev.pascal.dodo.todo")
}

/// Selected rows draw a rounded fill that reaches a little past the text.
final class RowBackground: NSTableRowView {
    /// A row in Today's tray of todos without a rank, and whether it opens or closes the tray.
    var tray: (top: Bool, bottom: Bool)?

    override var isFlipped: Bool { true }

    private var lane: NSRect {
        let left = Layout.left - Layout.outset, right = Layout.right - Layout.outset
        return NSRect(x: left, y: 0, width: bounds.width - left - right, height: bounds.height)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard let tray else { return }
        Theme.side.setFill()
        Self.rounded(lane, top: tray.top, bottom: tray.bottom, radius: 8).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        // An opened todo's own row is a sliver under its card.
        guard bounds.height > 2 else { return }
        guard let tray else {
            Theme.sel.setFill()
            NSBezierPath(roundedRect: lane, xRadius: 6, yRadius: 6).fill()
            return
        }

        // Inside the tray the selection keeps a little of the tray around it.
        var r = lane.insetBy(dx: 4, dy: 0)
        if tray.top { r.origin.y += 4; r.size.height -= 4 }
        if tray.bottom { r.size.height -= 4 }
        Theme.sideSel.setFill()
        NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
    }

    /// A rect rounded only at the corners of the ends it closes.
    private static func rounded(_ r: NSRect, top: Bool, bottom: Bool, radius: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        let t = top ? radius : 0, b = bottom ? radius : 0
        p.move(to: NSPoint(x: r.minX, y: r.minY + t))
        if top { p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + t, y: r.minY), radius: t) }
        p.line(to: NSPoint(x: r.maxX - t, y: r.minY))
        if top { p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY + t), radius: t) }
        p.line(to: NSPoint(x: r.maxX, y: r.maxY - b))
        if bottom { p.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.maxX - b, y: r.maxY), radius: b) }
        p.line(to: NSPoint(x: r.minX + b, y: r.maxY))
        if bottom { p.appendArc(from: NSPoint(x: r.minX, y: r.maxY), to: NSPoint(x: r.minX, y: r.maxY - b), radius: b) }
        p.close()
        return p
    }
}

final class KeyTable: NSTableView {
    weak var store: Store?
    private var focusWatch: NSKeyValueObservation?

    override var acceptsFirstResponder: Bool { true }

    // NSTableView only lets a click focus a text field in a selectable row. The detail and note
    // cards sit in rows that can't be selected, so without this their fields never take a click.
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // AppKit paints a white ground behind a field edited inside a table. It would show on an opened card.
        focusWatch = window?.observe(\.firstResponder) { w, _ in
            DispatchQueue.main.async {
                guard let editor = w.firstResponder as? NSTextView, editor.isFieldEditor else { return }
                editor.drawsBackground = false
                (editor.superview as? NSClipView)?.drawsBackground = false
            }
        }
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
            if let n = event.charactersIgnoringModifiers.flatMap({ Int($0) }), 0...6 ~= n, !store.selection.isEmpty {
                if !event.isARepeat { store.rank(n) }
                return
            }
        }
        if mods.isEmpty || mods == .shift, !event.isARepeat,
           let ch = event.charactersIgnoringModifiers?.lowercased(), ch.count == 1, let c = ch.first, c.isLetter,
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
        table.registerForDraggedTypes([.todo])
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
        private var hiddenTag: String?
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

        private var shownDetail: String?

        /// Pushes the store's rows and selection into the table.
        func apply() {
            guard let table else { return }
            let newRows = store.rows

            // A tag's own view doesn't repeat its name on every row.
            var newHidden: String?
            if case .tag(let t) = store.current { newHidden = t }
            let hadDetail = detailIndex(rows) != nil
            defer {
                // Closing the card hands the keys back to the list.
                if hadDetail, detailIndex(rows) == nil {
                    dropCards()
                    DispatchQueue.main.async { [weak table] in table?.window?.makeFirstResponder(table) }
                }
            }
            if newRows != rows, newHidden == hiddenTag { patchInPlace(newRows) }
            let selected = Set(store.selection)
            if newRows != rows || newHidden != hiddenTag {
                let oldFirst = table.selectedRowIndexes.first
                let focus = cardFocus()
                rows = newRows
                hiddenTag = newHidden
                applying = true
                table.reloadData()
                var idx = IndexSet(rows.indices.filter { i in rows[i].selectableID.map(selected.contains) ?? false })
                if idx.isEmpty, !store.selection.isEmpty, let old = oldFirst, let near = nearestSelectable(to: old) {
                    idx = [near]
                }
                table.selectRowIndexes(idx, byExtendingSelection: false)
                applying = false
                publishSelection()

                // A todo opened from search or the week can sit below the fold.
                if store.detailID != shownDetail, let i = detailIndex(rows) { table.scrollRowToVisible(i) }
                shownDetail = store.detailID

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

        /// When the same todos and notes stay in place, only the rows that changed reload, so finishing a
        /// step grows the next one. An open card is updated through its model, so its focus and text survive.
        private func patchInPlace(_ new: [Row]) {
            guard let table, new.count == rows.count else { return }
            let di = detailIndex(rows)
            guard detailIndex(new) == di, rows.map(\.selectableID) == new.map(\.selectableID) else { return }
            if let di {
                switch (rows[di], new[di]) {
                case (.detail(let old), .detail(let t)) where old.id == t.id: detailModel?.todo = t
                case (.noteDetail(let old), .noteDetail(let n)) where old.id == n.id: noteModel?.note = n
                default: return
                }
            }
            let changed = IndexSet(rows.indices.filter { rows[$0] != new[$0] && $0 != di })
            rows = new
            guard !changed.isEmpty else { return }
            applying = true
            table.reloadData(forRowIndexes: changed, columnIndexes: [0])
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
                table.noteHeightOfRows(withIndexesChanged: changed)
            }
            applying = false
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
            case .todo(let t, _, _, _, _) where t.id == store.detailID: return 1
            case .note(let n) where n.id == store.detailID: return 1
            case let r: return Layout.height(r)
            }
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].selectableID != nil }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let v = RowBackground()
            if let tray = trayRange, tray.contains(row) {
                v.tray = (top: row == tray.lowerBound, bottom: row == tray.upperBound - 1)
            }
            return v
        }

        /// Today's todos without a rank, which sit after its gap on a tray of the sidebar's tone.
        private var trayRange: Range<Int>? {
            guard store.current == .today, let g = rows.firstIndex(of: .gap), g + 1 < rows.count else { return nil }
            return (g + 1)..<rows.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let r = rows[row]
            if case .detail(let todo) = r { return detailHost(for: todo) }
            if case .noteDetail(let note) = r { return noteHost(for: note) }
            if case .strip(let a) = r { return NSHostingView(rootView: DayField(agenda: a)) }
            let cell = RowCell()
            cell.row = r
            cell.hiddenTag = hiddenTag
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

        // MARK: Drag to rank (Today only)

        private enum Drop { case rank(Int), tray }

        /// What a drop above `row` does to `id`. On a ranked row it takes that number, under the last one the
        /// number after it, and in the tray none. Nil where it changes nothing.
        private func drop(_ id: String, above row: Int) -> Drop? {
            guard store.current == .today else { return nil }
            var ranked: [(row: Int, id: String, rank: Int)] = []
            for (i, r) in rows.enumerated() { if case .todo(let t, let s?, _, false, _) = r { ranked.append((i, t.id, s)) } }
            if let tray = trayRange, row > tray.lowerBound || ranked.isEmpty && row == tray.lowerBound {
                return ranked.contains { $0.id == id } ? .tray : nil
            }
            let next = ranked.first { $0.row >= row }, last = ranked.last { $0.row < row }
            guard next?.id != id, last?.id != id else { return nil }
            return .rank(next?.rank ?? min((last?.rank ?? 0) + 1, 6))
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard store.current == .today, case .todo(let t, _, _, false, _) = rows[row], t.state == "open" else { return nil }
            let item = NSPasteboardItem()
            item.setString(t.id, forType: .todo)
            return item
        }

        private func dragged(_ info: NSDraggingInfo) -> [String] {
            info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: .todo) } ?? []
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            guard let id = dragged(info).first, drop(id, above: row) != nil else { return [] }
            tableView.setDropRow(row, dropOperation: .above)
            return .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            let ids = dragged(info)
            guard let id = ids.first, let drop = drop(id, above: row) else { return false }
            switch drop {
            case .rank(let n): store.setRank(ids, n)
            case .tray: store.setRank(ids, nil)
            }
            return true
        }
    }
}
