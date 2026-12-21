import AppKit
import SwiftUI

// Notes editor. An NSTextView, so spell check, autocorrect, dictation, Services and color emoji work.
// Light markdown is styled in place while typing, and data-detector matches get a dotted underline.

extension NSAttributedString.Key {
    /// A URL that opens when the text is clicked. Set by the styler, never stored.
    static let linkURL = NSAttributedString.Key("linkURL")
}

// MARK: Text view

class TextView: NSTextView {
    var placeholder = ""
    /// Called before AppKit sees a key. Return true to swallow it.
    var keyHandler: ((NSEvent) -> Bool)?
    /// A click on a styled link opens it.
    var opensLinks = false
    /// Held here because NSTextStorage keeps its delegate weakly.
    var styler: MarkdownStyler?

    static func make(font: NSFont, markdown: Bool, opensLinks: Bool = false) -> TextView {
        let tv = TextView(usingTextLayoutManager: false)
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.isAutomaticSpellingCorrectionEnabled = true
        tv.insertionPointColor = Theme.ink
        tv.font = font
        tv.textColor = Theme.ink
        tv.opensLinks = opensLinks
        if markdown {
            let styler = MarkdownStyler(baseFont: font)
            styler.textView = tv
            tv.styler = styler
            tv.textStorage?.delegate = styler
            tv.typingAttributes = styler.base
        }
        return tv
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), keyHandler?(event) == true { return }
        super.keyDown(with: event)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? Theme.sans(15), .foregroundColor: Theme.soft]
        placeholder.draw(at: NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0), y: textContainerInset.height), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        if opensLinks, let url = url(at: event) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    /// The link under the pointer, if the pointer sits on the glyph itself and not past a line end.
    func url(at event: NSEvent) -> URL? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let pt = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        let glyph = lm.glyphIndex(for: pt, in: tc)
        guard lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).contains(pt) else { return nil }
        let index = lm.characterIndexForGlyph(at: glyph)
        return ts.attribute(.linkURL, at: index, effectiveRange: nil) as? URL
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard opensLinks, let lm = layoutManager, let tc = textContainer, let ts = textStorage else { return }
        let origin = textContainerOrigin
        ts.enumerateAttribute(.linkURL, in: NSRange(location: 0, length: ts.length)) { value, range, _ in
            guard value != nil else { return }
            let glyphs = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            lm.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: tc) { rect, _ in
                self.addCursorRect(rect.offsetBy(dx: origin.x, dy: origin.y), cursor: .pointingHand)
            }
        }
    }

    /// Height of the laid-out text at the current container width.
    func fittingHeight() -> CGFloat {
        guard let lm = layoutManager, let tc = textContainer else { return 0 }
        lm.ensureLayout(for: tc)
        return ceil(lm.usedRect(for: tc).height) + textContainerInset.height * 2
    }
}

// MARK: Markdown styling

/// Restyles the whole text after every edit.
/// shortcut: full restyle per keystroke, fine for notes of a few KB, switch to dirty-line restyling past that.
final class MarkdownStyler: NSObject, NSTextStorageDelegate {
    let baseFont: NSFont
    weak var textView: NSTextView?

    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
    static let dotted = NSUnderlineStyle.single.union(.patternDot).rawValue

    /// Shared text may link to a file, a network drive or another app's command, so only these open.
    static func opens(_ url: URL) -> Bool { ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased()) }

    /// URLs, emails and phone numbers in `text`, with the URL each opens (SPEC 3.33).
    static func links(in text: String) -> [(range: NSRange, url: URL)] {
        let full = NSRange(location: 0, length: (text as NSString).length)
        return (detector?.matches(in: text, range: full) ?? []).compactMap { m in
            let url = m.resultType == .phoneNumber
                ? m.phoneNumber.flatMap { URL(string: "tel:" + $0.filter { $0.isNumber || $0 == "+" }) }
                : m.url
            return url.flatMap { opens($0) ? (m.range, $0) : nil }
        }
    }
    private static let heading = re("^(#{1,2}) ", .anchorsMatchLines)
    private static let list = re("^[ \\t]*(- )", .anchorsMatchLines)
    private static let quote = re("^(> )", .anchorsMatchLines)
    private static let code = re("`([^`\\n]+)`")
    private static let bold = re("\\*\\*([^*\\n]+?)\\*\\*")
    private static let italic = re("(?<![*\\w])\\*([^*\\s][^*\\n]*?)\\*(?![*\\w])")
    private static let link = re("\\[([^\\[\\]\\n]+)\\]\\(([^)\\s]+)\\)")

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    init(baseFont: NSFont) {
        self.baseFont = baseFont
        super.init()
    }

    var base: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = baseFont.pointSize * 0.3
        return [.font: baseFont, .foregroundColor: Theme.ink, .paragraphStyle: p]
    }

    /// The editors live on the main thread, so their text storage edits arrive there too.
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        let tv = textView
        guard MainActor.assumeIsolated({ tv?.hasMarkedText() }) != true else { return }
        style(storage)
    }

    func style(_ s: NSTextStorage) {
        let text = s.string
        let full = NSRange(location: 0, length: (text as NSString).length)
        s.setAttributes(base, range: full)

        let dim: (NSRange) -> Void = { s.addAttribute(.foregroundColor, value: Theme.soft, range: $0) }
        var claimed: [NSRange] = []
        let free: (NSRange) -> Bool = { r in !claimed.contains { NSIntersectionRange($0, r).length > 0 } }

        // Block marks.
        for m in Self.heading.matches(in: text, range: full) {
            let line = (text as NSString).lineRange(for: m.range)
            let size = baseFont.pointSize + (m.range(at: 1).length == 1 ? 4 : 2)
            s.addAttribute(.font, value: Theme.sans(size, .semibold), range: line)
            dim(m.range)
        }
        for m in Self.list.matches(in: text, range: full) {
            let line = (text as NSString).lineRange(for: m.range)
            let indent = ("- " as NSString).size(withAttributes: [.font: baseFont]).width
            let p = (base[.paragraphStyle] as! NSMutableParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
            p.headIndent = indent
            s.addAttribute(.paragraphStyle, value: p, range: line)
            dim(m.range(at: 1))
        }
        for m in Self.quote.matches(in: text, range: full) {
            let line = (text as NSString).lineRange(for: m.range)
            s.addAttribute(.foregroundColor, value: Theme.soft, range: line)
        }

        // Inline marks. Code claims its range first so nothing styles inside it.
        for m in Self.code.matches(in: text, range: full) where free(m.range) {
            s.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: baseFont.pointSize - 1, weight: .regular), .backgroundColor: Theme.quiet], range: m.range)
            dim(NSRange(location: m.range.location, length: 1))
            dim(NSRange(location: NSMaxRange(m.range) - 1, length: 1))
            claimed.append(m.range)
        }
        for m in Self.link.matches(in: text, range: full) where free(m.range) {
            let label = m.range(at: 1)
            dim(m.range)
            s.addAttribute(.foregroundColor, value: Theme.ink, range: label)
            if let url = URL(string: (text as NSString).substring(with: m.range(at: 2))), Self.opens(url) {
                s.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.soft, .linkURL: url], range: label)
            }
            claimed.append(m.range)
        }
        for (regex, trait) in [(Self.bold, NSFontTraitMask.boldFontMask), (Self.italic, .italicFontMask)] {
            for m in regex.matches(in: text, range: full) where free(m.range) {
                let inner = m.range(at: 1)
                s.enumerateAttribute(.font, in: inner) { value, r, _ in
                    guard let f = value as? NSFont else { return }
                    s.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: trait), range: r)
                }
                dim(NSRange(location: m.range.location, length: inner.location - m.range.location))
                dim(NSRange(location: NSMaxRange(inner), length: NSMaxRange(m.range) - NSMaxRange(inner)))
            }
        }

        // Data detector: URLs, emails and phone numbers, dotted.
        for (range, url) in Self.links(in: text) where free(range) {
            s.addAttributes([.underlineStyle: Self.dotted, .underlineColor: Theme.soft, .linkURL: url], range: range)
        }

        // Resetting attributes drops the fallback fonts AppKit chose, so emoji vanish until it picks them again.
        s.fixAttributes(in: full)
    }
}

// MARK: SwiftUI wrapper

struct NotesEditor: NSViewRepresentable {
    @Binding var text: String
    /// Called when editing ends (focus leaves) and on ⌘↩.
    var onCommit: () -> Void = {}
    var onEscape: (() -> Void)?
    var placeholder = ""

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> TextView {
        let tv = TextView.make(font: Theme.sans(15), markdown: true, opensLinks: true)
        tv.delegate = context.coordinator
        tv.string = text
        tv.placeholder = placeholder
        tv.keyHandler = { [weak coordinator = context.coordinator] e in
            if e.keyCode == 53, let esc = coordinator?.parent.onEscape { esc(); return true }
            // ⌘↩ commits.
            guard e.keyCode == 36 || e.keyCode == 76, e.modifierFlags.contains(.command) else { return false }
            coordinator?.parent.onCommit()
            return true
        }
        return tv
    }

    func updateNSView(_ tv: TextView, context: Context) {
        context.coordinator.parent = self
        if tv.string != text { tv.string = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: TextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400
        tv.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        return CGSize(width: width, height: max(tv.fittingHeight(), 22))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NotesEditor
        init(_ parent: NotesEditor) { self.parent = parent }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
        }

        func textDidEndEditing(_ n: Notification) { parent.onCommit() }
    }
}
