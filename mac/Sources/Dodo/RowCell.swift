import AppKit

// One painted line of the list. The look is docs/plan.md §3.1.

enum Layout {
    /// The page's side margins. Markers, titles and the day scale all start at `left`.
    static let left: CGFloat = 36
    static let right: CGFloat = 40
    /// How far the selection and an opened card reach past the text.
    static let outset: CGFloat = 12
    /// Titles start this far in, past the marker column.
    static let marker: CGFloat = 28
    static let detailHeight: CGFloat = 170

    static func height(_ row: Row) -> CGFloat {
        switch row {
        case .head, .noteHead: return 42
        case .header: return 44
        case .gap: return 28
        case .todo(_, let slot, let next, _, _): return slot != nil && next ? 72 : 34
        case .note: return 56
        case .message: return 56
        case .strip: return DayStrip.height + 22
        case .detail, .noteDetail: return detailHeight
        }
    }
}

final class RowCell: NSView {
    var row: Row = .message("", nil)
    /// The tag whose view this is. Its rows don't repeat the name.
    var hiddenTag: String?
    var onToggle: (() -> Void)?
    private var checkRect: NSRect = .zero

    /// Where each link in the title was drawn. A click there opens it instead of selecting the row.
    private var linkRects: [(rect: NSRect, url: URL)] = []

    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if checkRect.contains(p) { onToggle?() }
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
        case .head(let title, let right): drawHead(title, right)
        case .noteHead(let archived): drawHead(archived ? "Archived notes" : "Notes", archived ? "Show notes" : "Show archived", clicks: true)
        case .header(let title): put(attr(title, Theme.sans(12), Theme.soft), x: textX, baseline: baseline(Theme.sans(12), midY: 30))
        case .todo(let t, let slot, let next, let done, let time): drawTodo(t, slot, next, done, time)
        case .note(let n): drawNote(n)
        case .message(let a, let b):
            put(attr(a, Theme.sans(15), Theme.soft), x: Layout.left, baseline: baseline(Theme.sans(15), midY: 17))
            if let b { put(attr(b, Theme.sans(13), Theme.soft), x: Layout.left, baseline: baseline(Theme.sans(13), midY: 39)) }
        case .detail, .noteDetail, .strip, .gap: break
        }
    }

    private var textX: CGFloat { Layout.left + Layout.marker }
    private var rightX: CGFloat { bounds.width - Layout.right }

    private func style(_ font: NSFont) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [.font: font]
        a[.kern] = Theme.kern(font.pointSize)
        return a
    }

    private func attr(_ s: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        // Otherwise a cut title is squeezed first.
        p.tighteningFactorForTruncation = 0
        return NSAttributedString(string: s, attributes: style(font).merging([.foregroundColor: color, .paragraphStyle: p]) { $1 })
    }

    /// The baseline that centers a line of `font` on `midY`. Akkurat's own metrics are off, but its capitals are as tall as the system font's.
    private func baseline(_ font: NSFont, midY: CGFloat) -> CGFloat {
        let f = NSFont.systemFont(ofSize: font.pointSize)
        return midY + (f.ascender + f.descender) / 2
    }

    /// Draws one line and returns the width it took. Right-aligns against `x` when `right` is set.
    @discardableResult
    private func put(_ a: NSAttributedString, x: CGFloat, baseline: CGFloat, maxX: CGFloat? = nil, right: Bool = false) -> CGFloat {
        let full = width(a)
        let left = right ? x - full : x
        let w = max(0, min(full, (maxX ?? bounds.width) - left))
        // Without line fragment origins, the rect's origin is the baseline.
        a.draw(with: NSRect(x: left, y: baseline.rounded(.down), width: w, height: 0), options: .truncatesLastVisibleLine)
        return w
    }

    private func width(_ a: NSAttributedString) -> CGFloat { ceil(a.size().width) }

    private func drawHead(_ title: String, _ right: String?, clicks: Bool = false) {
        let base = baseline(Theme.sans(15), midY: 14)
        put(attr(title, Theme.sans(15, .semibold), Theme.ink), x: Layout.left, baseline: base)
        guard let right else { return }
        let w = put(attr(right, Theme.sans(15), Theme.soft), x: rightX, baseline: base, right: true)
        if clicks { checkRect = NSRect(x: rightX - w, y: 0, width: w, height: 28) }
    }

    /// Tag names after a title, when there is room left for them.
    private func drawTags(_ tags: [String], x: CGFloat, baseline: CGFloat, maxX: CGFloat) {
        let names = tags.filter { $0 != hiddenTag }.joined(separator: ", ")
        guard !names.isEmpty, maxX - x > 30 else { return }
        put(attr(names, Theme.sans(12), Theme.soft), x: x, baseline: baseline, maxX: maxX)
    }

    /// A ring, a plan number or a check mark. All of them sit on one axis, 7 pt into the marker column.
    private func drawMarker(_ t: Todo, _ slot: Int?, _ font: NSFont, _ next: Bool, _ done: Bool, _ baseline: CGFloat) {
        let x = Layout.left + 7, y = bounds.midY
        if done {
            let check = NSBezierPath()
            check.move(to: NSPoint(x: x - 5, y: y + 0.5))
            check.line(to: NSPoint(x: x - 1.8, y: y + 3.7))
            check.line(to: NSPoint(x: x + 5, y: y - 3.5))
            check.lineWidth = 1.5
            Theme.soft.setStroke()
            check.stroke()
        } else if let slot {
            let n = attr("\(slot)", font, next ? Theme.now : Theme.soft)
            put(n, x: x - n.size().width / 2, baseline: baseline)
        } else {
            let ring = NSBezierPath(ovalIn: NSRect(x: x - 6, y: y - 6, width: 12, height: 12))
            ring.lineWidth = 1
            if t.state == "waiting" { ring.setLineDash([2.5, 2], count: 2, phase: 0) }
            Theme.mark.setStroke()
            ring.stroke()
        }
    }

    private func drawTodo(_ t: Todo, _ slot: Int?, _ next: Bool, _ done: Bool, _ time: String?) {
        // The open card shows this todo, so its own row collapses to a sliver.
        guard bounds.height > 2 else { return }
        checkRect = NSRect(x: Layout.left - Layout.outset, y: 0, width: Layout.marker + Layout.outset - 4, height: bounds.height)

        let fact = t.fact(done: done, time: time).map { attr($0.text, Theme.sans(12), $0.late ? Theme.ink : Theme.soft) }
        let maxX = rightX - (fact.map { width($0) + 12 } ?? 0)

        // The next step is the headline. A title too long for 26 pt shrinks before it truncates.
        var font = Theme.sans(15)
        if slot != nil && next {
            let full = (t.title as NSString).size(withAttributes: style(Theme.sans(26))).width
            font = Theme.sans(max(18, min(26, floor(26 * (maxX - textX) / max(full, 1)))))
        }
        let base = baseline(font, midY: bounds.midY)
        drawMarker(t, slot, font, next, done, base)
        if let fact { put(fact, x: rightX, baseline: base, right: true) }

        let title = NSMutableAttributedString(attributedString: attr(t.title, font, done ? Theme.soft : Theme.ink))

        // A finished plan step is crossed off.
        if done && slot != nil {
            title.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: Theme.soft],
                                range: NSRange(location: 0, length: title.length))
        }

        for (range, url) in MarkdownStyler.links(in: t.title) {
            title.addAttributes([.underlineStyle: MarkdownStyler.dotted, .underlineColor: Theme.soft], range: range)
            let left = textX + width(title.attributedSubstring(from: NSRange(location: 0, length: range.location)))
            let right = min(left + width(title.attributedSubstring(from: range)), maxX)
            if right > left { linkRects.append((NSRect(x: left, y: 0, width: right - left, height: bounds.height), url)) }
        }
        if t.series != nil { title.append(attr("  ↻", .systemFont(ofSize: 12), Theme.soft)) }
        let w = put(title, x: textX, baseline: base, maxX: maxX)
        drawTags(t.tags, x: textX + w + 8, baseline: base, maxX: maxX)
        setAccessibilityLabel(t.title)
    }

    private func drawNote(_ n: Note) {
        // The open card shows this note, so its own row collapses to a sliver.
        guard bounds.height > 2 else { return }
        let lines = n.body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let title = n.title.isEmpty ? (lines.first ?? "") : n.title
        let excerpt = (n.title.isEmpty ? lines.dropFirst() : lines[...]).first ?? ""
        let base = baseline(Theme.sans(15), midY: excerpt.isEmpty ? bounds.midY : bounds.midY - 10)

        var maxX = rightX
        if n.pinned { maxX -= put(attr("Pinned", Theme.sans(12), Theme.soft), x: rightX, baseline: base, right: true) + 12 }
        let w = put(attr(title.isEmpty ? "Empty note" : title, Theme.sans(15), title.isEmpty ? Theme.soft : Theme.ink), x: Layout.left, baseline: base, maxX: maxX)
        drawTags(n.tags, x: Layout.left + w + 8, baseline: base, maxX: maxX)
        if !excerpt.isEmpty {
            put(attr(excerpt, Theme.sans(13), Theme.soft), x: Layout.left, baseline: baseline(Theme.sans(13), midY: bounds.midY + 10), maxX: rightX)
        }
        setAccessibilityLabel(title)
    }
}
