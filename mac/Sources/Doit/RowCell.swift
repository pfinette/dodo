import AppKit

// One painted line of the list. Layout follows the Today device in docs/mockups/doit.html.

enum Layout {
    static let rowHeight: CGFloat = 32
    static let headerHeight: CGFloat = 36
    static let messageHeight: CGFloat = 96
    static let detailHeight: CGFloat = 170
    static let noteHeight: CGFloat = 48

    static func height(_ row: Row) -> CGFloat {
        switch row {
        // A title with a date under it (Today) takes a second line.
        case .head(_, let sub, _, _): return sub.flatMap(Int.init) == nil && sub != nil ? 66 : 52
        case .noteHead: return 52
        case .note: return noteHeight
        case .header: return headerHeight
        case .message: return messageHeight
        case .detail, .noteDetail: return detailHeight
        default: return rowHeight
        }
    }
}

final class RowCell: NSView {
    var row: Row = .message("", nil)
    var letters: [String: String] = [:]
    var onToggle: (() -> Void)?
    private var checkRect: NSRect = .zero

    /// Where each link in the title was drawn. A click there opens it instead of selecting the row.
    private var linkRects: [(rect: NSRect, url: URL)] = []

    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if !checkRect.isEmpty, checkRect.insetBy(dx: -6, dy: -8).contains(p) { onToggle?() }
        else if let link = linkRects.first(where: { $0.rect.contains(p) }) { NSWorkspace.shared.open(link.url) }
        else { super.mouseDown(with: event) }
    }

    override func resetCursorRects() {
        for l in linkRects { addCursorRect(l.rect, cursor: .pointingHand) }
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        checkRect = .zero
        let hadLinks = !linkRects.isEmpty
        linkRects = []
        defer { if hadLinks || !linkRects.isEmpty { window?.invalidateCursorRects(for: self) } }
        switch row {
        case .head(let title, let sub, let done, let total): drawHead(title, sub, done, total)
        case .header(let title, let right): drawHeader(title, right)
        case .todo(let t, let slot, let next, let done, let indent, let time): drawTodo(t, slot, next, done, indent, time)
        case .empty(let n): drawEmpty(n)
        case .note(let n): drawNote(n)
        case .message(let a, let b): drawMessage(a, b)
        case .noteHead(let n, let archived): drawNoteHead(n, archived)
        case .detail, .noteDetail: break
        }
    }

    private func attr(_ s: String, _ font: NSFont, _ color: NSColor, kern: CGFloat = 0) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: kern, .paragraphStyle: p])
    }

    private func lineHeight(_ f: NSFont) -> CGFloat { ceil(f.ascender - f.descender + f.leading) }

    /// Draws one line centered on `midY`. Right-aligns against `x` when `right` is set.
    @discardableResult
    private func put(_ a: NSAttributedString, x: CGFloat, midY: CGFloat? = nil, maxX: CGFloat? = nil, right: Bool = false) -> CGFloat {
        let font = a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 12)
        let h = lineHeight(font)
        let w = ceil(a.size().width)
        let left = right ? x - w : x
        let limit = maxX ?? bounds.width
        let rect = NSRect(x: left, y: (midY ?? bounds.height / 2) - h / 2, width: max(0, min(w, limit - left)), height: h)
        a.draw(in: rect)
        return w
    }

    private func width(_ a: NSAttributedString) -> CGFloat { ceil(a.size().width) }

    private func stroke(_ rect: NSRect, radius: CGFloat, color: NSColor, line: CGFloat = 1, dash: Bool = false) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: line / 2, dy: line / 2), xRadius: radius, yRadius: radius)
        path.lineWidth = line
        if dash { path.setLineDash([2, 2], count: 2, phase: 0) }
        color.setStroke()
        path.stroke()
    }

    private func drawHead(_ title: String, _ sub: String?, _ done: Int, _ total: Int) {
        let midY: CGFloat = 26
        drawTitle(title, sub)
        guard total > 0 else { return }
        var rx = bounds.width - 16
        let tally = attr("\(done)/\(total)", Theme.mono(11, .medium), done > 0 ? Theme.accentText : Theme.screenDim)
        rx -= put(tally, x: rx, midY: midY, right: true) + 12
        for i in (0..<total).reversed() {
            let r = NSRect(x: rx - 6, y: midY - 6, width: 6, height: 12)
            (i < done ? Theme.accentFill : Theme.unlit).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1, yRadius: 1).fill()
            rx -= 9
        }
    }

    /// A bold title. A count sits beside it, any other line (Today's date) under it.
    private func drawTitle(_ title: String, _ sub: String?) {
        let w = put(attr(title, Theme.sans(22, .bold), Theme.screenText), x: 16, midY: 26)
        guard let sub, sub != "0" else { return }
        if Int(sub) != nil {
            put(attr(sub, Theme.sans(22, .light), Theme.screenFaint), x: 16 + w + 10, midY: 26)
        } else {
            put(attr(sub, Theme.sans(12), Theme.screenDim), x: 16, midY: 50)
        }
    }

    private func drawHeader(_ title: String, _ right: String?) {
        let midY: CGFloat = 22
        let w = put(attr(title.uppercased(), Theme.mono(10, .medium), Theme.screenDim, kern: 1.4), x: 16, midY: midY)
        var end = bounds.width - 16
        if let right { end -= put(attr(right, Theme.mono(11, .medium), Theme.screenDim), x: end, midY: midY, right: true) + 10 }
        Theme.rowLine.setFill()
        NSRect(x: 16 + w + 10, y: midY, width: max(0, end - (16 + w + 10)), height: 1).fill()
    }

    private func drawSlot(_ n: Int, state: SlotState, x: CGFloat) {
        let r = NSRect(x: x, y: (bounds.height - 20) / 2, width: 20, height: 20)
        let num = { (c: NSColor) in
            let a = self.attr("\(n)", Theme.mono(11, .semibold), c)
            self.put(a, x: r.midX - self.width(a) / 2, midY: r.midY)
        }
        switch state {
        case .done:
            Theme.accentFill.setFill()
            NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
            num(Theme.onAccent)
        case .next:
            stroke(r, radius: 3, color: Theme.accentText, line: 1.5)
            num(Theme.accentText)
        case .plain:
            stroke(r, radius: 3, color: Theme.chipEdge)
            num(Theme.screenDim)
        case .empty:
            stroke(r, radius: 3, color: Theme.chipEdge, dash: true)
            num(Theme.screenFaint)
        }
    }

    private enum SlotState { case done, next, plain, empty }

    private func drawTagBoxes(endingAt rx: CGFloat, _ names: [String]) -> CGFloat {
        var x = rx
        for letter in names.compactMap({ letters[$0] }).reversed() {
            let r = NSRect(x: x - 14, y: (bounds.height - 14) / 2, width: 14, height: 14)
            stroke(r, radius: 2, color: Theme.tagEdge)
            let a = attr(letter.uppercased(), Theme.mono(9, .semibold), Theme.screenDim)
            put(a, x: r.midX - width(a) / 2, midY: r.midY)
            x -= 17
        }
        return x
    }

    private func drawTodo(_ t: Todo, _ slot: Int?, _ next: Bool, _ done: Bool, _ indent: Bool, _ time: String?) {
        // The open card shows this todo, so its own row collapses to a sliver.
        guard bounds.height > 2 else { return }
        var x: CGFloat = 16
        if let slot {
            drawSlot(slot, state: done ? .done : (next ? .next : .plain), x: x)
            x += 30
        } else if indent {
            x += 30
        }

        // Checkbox. A waiting todo's is dashed, since the next move is someone else's.
        let box = NSRect(x: x, y: (bounds.height - 15) / 2, width: 15, height: 15)
        checkRect = box
        let waiting = t.state == "waiting" && !done
        let boxColor = done || waiting ? Theme.screenDim : Theme.segLit
        let circle = NSBezierPath(ovalIn: box.insetBy(dx: 0.75, dy: 0.75))
        circle.lineWidth = 1.5
        if waiting { circle.setLineDash([2.5, 2], count: 2, phase: 0) }
        boxColor.setStroke()
        circle.stroke()
        if done {
            let a = attr("✓", Theme.sans(9, .semibold), Theme.screenDim)
            put(a, x: box.midX - width(a) / 2, midY: box.midY)
        }
        x += 25

        // Right side, from the edge inward: meta column, tag boxes, carried count.
        var rx = bounds.width - 16
        let meta: (NSAttributedString, Bool)?
        if waiting {
            // Days spent waiting, red once the check-back date has passed (3.154).
            let color = t.overdueDays > 0 ? Theme.overdueText : Theme.screenDim
            meta = t.ageDays > 0 ? (attr("\(t.ageDays)D", Theme.mono(11, .medium), color, kern: 0.5), false) : nil
        } else if t.overdueDays > 0 && !done {
            meta = (attr("\(t.overdueDays)D", Theme.mono(11, .medium), Theme.overdueText, kern: 0.5), true)
        } else if let time {
            meta = (attr(time, Theme.mono(11, .medium), Theme.screenDim, kern: 0.5), false)
        } else if t.carried > 0 && !done {
            meta = (attr("CARRIED \(t.carried)×", Theme.mono(11, .medium), Theme.screenText, kern: 0.5), false)
        } else if t.ageDays > 3, t.date == nil, t.series == nil {
            // Age flags undecided todos. A dated or repeating todo is decided, and overdue covers a missed one.
            meta = (attr("\(t.ageDays)D", Theme.mono(11, .medium), Theme.screenDim, kern: 0.5), false)
        } else {
            meta = nil
        }
        var metaWidth: CGFloat = 0
        if let (a, lamp) = meta {
            let w = put(a, x: rx, right: true)
            metaWidth = w + (lamp ? 13 : 0)
            if lamp {
                let r = NSRect(x: rx - w - 13, y: bounds.height / 2 - 3.5, width: 7, height: 7)
                NSGraphicsContext.saveGraphicsState()
                if Theme.isDark(effectiveAppearance) {
                    let glow = NSShadow()
                    glow.shadowColor = Theme.overdueLamp.withAlphaComponent(0.55)
                    glow.shadowBlurRadius = 6
                    glow.set()
                }
                Theme.overdueLamp.setFill()
                NSBezierPath(ovalIn: r).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        // The column keeps tag boxes aligned for short info and widens for longer info.
        rx -= max(74, metaWidth) + 10
        rx = drawTagBoxes(endingAt: rx, t.tags)
        if !t.tags.compactMap({ letters[$0] }).isEmpty { rx -= 7 }

        let title = NSMutableAttributedString(attributedString: attr(t.title, Theme.sans(14), done ? Theme.screenDim : Theme.screenText))
        let maxX = rx - 4
        for (range, url) in MarkdownStyler.links(in: t.title) {
            title.addAttributes([.underlineStyle: MarkdownStyler.dotted, .underlineColor: Theme.screenDim], range: range)
            let left = x + width(title.attributedSubstring(from: NSRange(location: 0, length: range.location)))
            let right = min(left + width(title.attributedSubstring(from: range)), maxX)
            if right > left { linkRects.append((NSRect(x: left, y: 0, width: right - left, height: bounds.height), url)) }
        }
        if t.series != nil { title.append(attr("  ↻", Theme.sans(12), Theme.screenDim)) }
        put(title, x: x, maxX: maxX)

        Theme.rowLine.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        setAccessibilityLabel(t.title)
    }

    private func drawEmpty(_ n: Int) {
        drawSlot(n, state: .empty, x: 16)
        put(attr("Open slot", Theme.sans(13), Theme.screenFaint), x: 16 + 30 + 25)
    }

    private func drawNoteHead(_ count: Int, _ archived: Bool) {
        drawTitle("Notes", "\(count)")
        let label = attr("ARCHIVED", Theme.din(11), archived ? Theme.screenText : Theme.screenDim, kern: 1.2)
        let w = put(label, x: bounds.width - 16, midY: 26, right: true)
        checkRect = NSRect(x: bounds.width - 16 - w, y: 16, width: w, height: 20)
    }

    /// "3D", "5H" or "NOW" for a millisecond timestamp.
    private func age(_ ms: Int64) -> String {
        let secs = max(0, Date().timeIntervalSince1970 - Double(ms) / 1000)
        if secs < 3600 { return secs < 60 ? "NOW" : "\(Int(secs / 60))M" }
        return secs < 86400 ? "\(Int(secs / 3600))H" : "\(Int(secs / 86400))D"
    }

    private func drawNote(_ n: Note) {
        // The open card shows this note, so its own row collapses to a sliver.
        guard bounds.height > 2 else { return }
        let lines = n.body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let title = n.title.isEmpty ? (lines.first ?? "") : n.title
        let excerpt = (n.title.isEmpty ? lines.dropFirst() : lines[...]).first ?? ""
        let midY = bounds.height / 2

        var rx = bounds.width - 16
        rx -= put(attr(age(n.modifiedAt), Theme.mono(11, .medium), Theme.screenDim, kern: 0.5), x: rx, midY: midY, right: true) + 14
        rx = drawTagBoxes(endingAt: rx, n.tags)
        if !n.tags.compactMap({ letters[$0] }).isEmpty { rx -= 7 }

        if n.pinned {
            let r = NSRect(x: 16, y: (excerpt.isEmpty ? midY : midY - 8) - 3, width: 6, height: 6)
            Theme.segLit.setFill()
            NSBezierPath(ovalIn: r).fill()
        }
        put(attr(title.isEmpty ? "Empty note" : title, Theme.sans(14), title.isEmpty ? Theme.screenDim : Theme.screenText), x: 30, midY: excerpt.isEmpty ? midY : midY - 8, maxX: rx - 4)
        if !excerpt.isEmpty { put(attr(excerpt, Theme.sans(12), Theme.screenDim), x: 30, midY: midY + 10, maxX: rx - 4) }
        Theme.rowLine.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        setAccessibilityLabel(title)
    }

    private func drawMessage(_ a: String, _ b: String?) {
        let top = b == nil ? bounds.height / 2 : bounds.height / 2 - 11
        let t = attr(a.uppercased(), Theme.mono(15, .regular), Theme.screenDim, kern: 2)
        put(t, x: bounds.width / 2 - width(t) / 2, midY: top)
        if let b {
            let s = attr(b, Theme.sans(12), Theme.screenDim)
            put(s, x: bounds.width / 2 - width(s) / 2, midY: top + 26)
        }
    }
}
