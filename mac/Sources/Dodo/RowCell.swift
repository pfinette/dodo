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
        case .todo: return 34
        case .note: return 56
        case .message: return 56
        case .strip: return DayField.height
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

    /// A ring, a rank or a check mark. All of them sit on one axis, 7 pt into the marker column.
    private func drawMarker(_ t: Todo, _ slot: Int?, _ font: NSFont, _ done: Bool, _ baseline: CGFloat) {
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
            let n = attr("\(slot)", font, Theme.soft)
            put(n, x: x - n.size().width / 2, baseline: baseline)
        } else {
            let ring = NSBezierPath(ovalIn: NSRect(x: x - 6, y: y - 6, width: 12, height: 12))
            ring.lineWidth = 1
            if t.state == "waiting" { ring.setLineDash([2.5, 2], count: 2, phase: 0) }
            Theme.mark.setStroke()
            ring.stroke()
        }
    }

    /// A highlighter stroke behind a title, from `x0` to `x1`.
    private func drawSwipe(from x0: CGFloat, to x1: CGFloat, seed: String) {
        NSGraphicsContext.saveGraphicsState()
        for (i, shape) in Swipe.shapes(from: x0, to: x1, mid: bounds.midY + 1, half: 10, seed: seed).enumerated() {
            (i == 0 ? Theme.marker : Theme.pool).setFill()
            shape.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawTodo(_ t: Todo, _ slot: Int?, _ next: Bool, _ done: Bool, _ time: String?) {
        // The open card shows this todo, so its own row collapses to a sliver.
        guard bounds.height > 2 else { return }
        checkRect = NSRect(x: Layout.left - Layout.outset, y: 0, width: Layout.marker + Layout.outset - 4, height: bounds.height)

        let fact = t.fact(done: done, time: time).map { attr($0.text, Theme.sans(12), $0.late ? Theme.ink : Theme.soft) }
        let maxX = rightX - (fact.map { width($0) + 12 } ?? 0)

        // The next step is set in bold over a highlighter swipe.
        let current = slot != nil && next && !done
        let font = Theme.sans(15, current ? .bold : .regular)
        let base = baseline(font, midY: bounds.midY)
        drawMarker(t, slot, Theme.sans(15), done, base)
        if let fact { put(fact, x: rightX, baseline: base, right: true) }

        let title = NSMutableAttributedString(attributedString: attr(t.title, font, done ? Theme.soft : current ? Theme.onMarker : Theme.ink))
        if current { drawSwipe(from: textX, to: textX + min(width(title), maxX - textX), seed: t.id) }

        // A finished todo that had a rank is crossed off.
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
        drawTags(t.tags, x: textX + w + (current ? 14 : 8), baseline: base, maxX: maxX)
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

/// A hand-drawn highlighter stroke. The seed fixes the wobble, so the same stroke comes back on every
/// redraw. The pen tips are cut on a slant, the edges waver, and ink pools where the pen lands and lifts.
/// The first shape is the stroke, filled in `Theme.marker`. The rest are pools, filled over it in `Theme.pool`.
enum Swipe {
    static func shapes(from x0: CGFloat, to x1: CGFloat, mid: CGFloat, half: CGFloat, seed: String) -> [NSBezierPath] {
        var r = Wobble(seed)
        let a = x0 - 5 - r.in(0, 2), b = x1 + 4 + r.in(0, 3)
        let rise = r.in(-1.6, 1.6)
        let steps = max(2, Int((b - a) / 18))
        func y(_ i: Int, _ edge: CGFloat) -> CGFloat {
            mid + edge + rise * (CGFloat(i) / CGFloat(steps) - 0.5) + r.in(-1.2, 1.2)
        }

        var pts: [NSPoint] = []
        for i in 0...steps { pts.append(NSPoint(x: a + (b - a) * CGFloat(i) / CGFloat(steps) + (i == 0 ? r.in(2, 4) : 0), y: y(i, -half))) }
        pts.append(NSPoint(x: b + r.in(1, 2.5), y: mid + rise / 2 + r.in(-2, 2)))
        for i in stride(from: steps, through: 0, by: -1) {
            pts.append(NSPoint(x: a + (b - a) * CGFloat(i) / CGFloat(steps) - (i == steps ? r.in(2, 5) : 0), y: y(i, half)))
        }

        var out = [smooth(pts)]
        for (x, w) in [(a + r.in(1, 3), r.in(5, 8)), (b - r.in(5, 9), r.in(3, 6))] {
            let blob = NSRect(x: x, y: mid - half + r.in(1, 2), width: w, height: half * 2 - r.in(2, 4))
            out.append(NSBezierPath(roundedRect: blob, xRadius: 2.5, yRadius: 4))
        }
        return out
    }

    /// A closed outline through the midpoints of `pts`, with each point as the curve's pull.
    private static func smooth(_ pts: [NSPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        func m(_ p: NSPoint, _ q: NSPoint) -> NSPoint { NSPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2) }
        path.move(to: m(pts[pts.count - 1], pts[0]))
        for i in pts.indices { path.curve(to: m(pts[i], pts[(i + 1) % pts.count]), controlPoint: pts[i]) }
        path.close()
        return path
    }
}

/// Repeatable jitter for hand-drawn shapes. One seed always gives the same numbers.
struct Wobble {
    private var s: UInt64

    init(_ seed: String) {
        s = seed.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    mutating func `in`(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return lo + (hi - lo) * CGFloat(z >> 11) / CGFloat(1 << 53)
    }
}
