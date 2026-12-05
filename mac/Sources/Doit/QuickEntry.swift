import AppKit
import Carbon.HIToolbox
import SwiftUI

// Quick entry. A floating panel opened by the global hotkey ⌃Space.
// Wire it in the app with `QuickEntry.shared.install()` at launch and `QuickEntry.shared.show()` for ⌘N.

@MainActor
final class QuickEntry: NSObject, NSWindowDelegate, NSTextViewDelegate {
    static let shared = QuickEntry()

    private static let width: CGFloat = 640
    private static let pad: CGFloat = 12
    private static let inner: CGFloat = 14
    private static let controlsHeight: CGFloat = 46

    private let panel = EntryPanel()
    private let face = PlateView(kind: .face)
    private let screen = PlateView(kind: .screen)
    private let titleView = TextView.make(font: Theme.sans(17), markdown: false)
    private let notesView = TextView.make(font: Theme.sans(13), markdown: true)
    private let lcd = LCDView()
    private let hint = NSTextField(labelWithString: "")

    private var hotKey: EventHotKeyRef?
    private var parseTask: Task<Void, Never>?
    private var lastParse: ParseResult?
    private var busy = false
    private var dismissing = false

    /// A failed save's message. The readout keeps it until the text changes.
    private var error: String?

    /// Entries whose save failed while another was typed. Each comes back once the panel closes.
    private var failed: [(text: String, notes: String, error: String)] = []

    private override init() {
        super.init()
        panel.contentView = face
        panel.delegate = self
        face.addSubview(screen)
        screen.addSubview(titleView)
        screen.addSubview(notesView)
        face.addSubview(lcd)
        face.addSubview(hint)

        titleView.placeholder = "New to-do"
        titleView.delegate = self
        titleView.keyHandler = { [unowned self] in titleKey($0) }
        notesView.placeholder = "Notes"
        notesView.delegate = self
        notesView.keyHandler = { [unowned self] in notesKey($0) }
        hint.isBezeled = false
        hint.drawsBackground = false
    }

    // MARK: Hotkey

    /// Registers ⌃Space. Carbon hot keys need no accessibility permission.
    func install() {
        guard hotKey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Task { @MainActor in QuickEntry.shared.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x574F5052), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey), id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { NSLog("Doit: ⌃Space registration failed (\(status))") }
    }

    func toggle() {
        panel.isVisible ? save(waitForFetch: false) : show()
    }

    // MARK: Show and hide

    func show(text: String = "", notes: String = "") {
        // ⌘N on an open panel keeps what is typed.
        if panel.isVisible, text.isEmpty, notes.isEmpty { return panel.makeKeyAndOrderFront(nil) }
        titleView.string = text
        notesView.string = notes
        error = nil
        setReadout(nil)
        busy = false
        titleView.isEditable = true
        notesView.isEditable = true
        layout()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vis = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameTopLeftPoint(NSPoint(x: vis.midX - size.width / 2, y: vis.maxY - vis.height * 0.2))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(titleView)
        updateHint()
        if !text.isEmpty { scheduleParse() }
    }

    private func hide() {
        parseTask?.cancel()
        dismissing = true
        panel.orderOut(nil)
        dismissing = false
        titleView.string = ""
        notesView.string = ""
        lastParse = nil
        error = nil
        if !failed.isEmpty {
            let f = failed.removeFirst()
            DispatchQueue.main.async { self.restore(f.text, f.notes, f.error) }
        }
    }

    /// Puts a failed entry back with its error. It waits its turn if another entry is being typed.
    private func restore(_ text: String, _ notes: String, _ message: String) {
        if panel.isVisible, !(titleView.string.isEmpty && notesView.string.isEmpty) {
            failed.append((text, notes, message))
            return
        }
        show(text: text, notes: notes)
        error = message
        setReadout(lastParse)
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking away saves a non-empty entry (SPEC 3.15). Esc discards.
        guard panel.isVisible, !dismissing, !busy else { return }
        save(waitForFetch: false)
    }

    /// Saves an open entry on quit, where no resign-key event fires.
    func flush() {
        guard panel.isVisible, !dismissing, !busy else { return }
        save(waitForFetch: false)
    }

    // MARK: Save

    /// Return and ⌘↩ wait for a pasted URL's title. Click-away doesn't, since the panel is no longer key.
    private func save(waitForFetch: Bool) {
        // A save that waits for a page title is already under way. Saving again would add the todo twice.
        guard !busy else { return }
        let title = titleView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = notesView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !(title.isEmpty && notes.isEmpty) else { return hide() }
        var args: [String: Any] = ["text": title]
        if !notes.isEmpty { args["notes"] = notes }
        let fetches = title.contains("://") || lastParse?.url != nil

        if fetches && waitForFetch {
            busy = true
            titleView.isEditable = false
            notesView.isEditable = false
            lcd.set("FETCHING TITLE")
            Task {
                do {
                    try await Bus.shared.write("todo.add", args)
                    hide()
                } catch {
                    busy = false
                    titleView.isEditable = true
                    notesView.isEditable = true
                    self.error = error.localizedDescription
                    setReadout(lastParse)
                }
            }
        } else {
            hide()
            Task {
                // A failed save puts the text back, so it loses nothing.
                do { try await Bus.shared.write("todo.add", args) } catch { restore(title, notes, error.localizedDescription) }
            }
        }
    }

    // MARK: Keys

    private func titleKey(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch e.keyCode {
        case 53: if !busy { hide() }
        case 36, 76:
            if flags.contains(.command) { focusNotes() } else { save(waitForFetch: true) }
        case 48 where flags.isEmpty: focusNotes()
        default: return false
        }
        return true
    }

    private func notesKey(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch e.keyCode {
        case 53: if !busy { hide() }
        case 36 where flags.contains(.command), 76 where flags.contains(.command): save(waitForFetch: true)
        case 48 where flags == .shift:
            panel.makeFirstResponder(titleView)
            updateHint()
        default: return false
        }
        return true
    }

    private func focusNotes() {
        panel.makeFirstResponder(notesView)
        updateHint()
    }

    private func updateHint() {
        let text = panel.firstResponder === notesView
            ? "⌘↩ SAVE   ⇧⇥ TITLE   ESC CANCEL"
            : "↩ SAVE   ⇥ NOTES   ESC CANCEL"
        hint.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: Theme.din(10), .foregroundColor: Theme.dimLabel, .kern: 1.2,
        ])
        hint.sizeToFit()
        layoutHint()
    }

    // MARK: Text changes

    func textView(_ tv: NSTextView, shouldChangeTextIn range: NSRange, replacementString s: String?) -> Bool {
        // The title is one line. A pasted multi-line string becomes one line.
        guard tv === titleView, let s, s.contains(where: \.isNewline) else { return true }
        let flat = s.split(whereSeparator: \.isNewline).joined(separator: " ")
        tv.insertText(flat, replacementRange: range)
        return false
    }

    func textDidChange(_ n: Notification) {
        layout()
        if error != nil {
            error = nil
            setReadout(lastParse)
        }
        if (n.object as? NSTextView) === titleView {
            titleView.typingAttributes = Self.titleAttributes
            scheduleParse()
        }
    }

    private static var titleAttributes: [NSAttributedString.Key: Any] {
        [.font: Theme.sans(17), .foregroundColor: Theme.screenText]
    }

    // MARK: Parse

    /// Asks the core what it understood, 80 ms after the last keystroke.
    private func scheduleParse() {
        parseTask?.cancel()
        let text = titleView.string
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            lastParse = nil
            setReadout(nil)
            underline([])
            return
        }
        parseTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            guard let result = try? await Bus.shared.call("parse", ["text": text], as: ParseResult.self),
                  !Task.isCancelled, text == titleView.string else { return }
            lastParse = result
            setReadout(result)
            underline(result.spans)
        }
    }

    private func underline(_ spans: [Span]) {
        guard let storage = titleView.textStorage, !titleView.hasMarkedText() else { return }
        let full = NSRange(location: 0, length: storage.length)
        storage.removeAttribute(.underlineStyle, range: full)
        storage.removeAttribute(.underlineColor, range: full)
        for s in spans {
            let r = NSRange(location: s.start, length: s.end - s.start)
            guard r.length > 0, NSMaxRange(r) <= storage.length else { continue }
            storage.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.screenDim], range: r)
        }
    }

    private func setReadout(_ p: ParseResult?) {
        if let error { return lcd.set("ERR " + error, error: true) }
        var parts: [String] = []
        if p?.waiting == true { parts.append("WAITING") }
        if let d = p?.date { parts.append(Dates.day(d)) }
        parts += p?.tags ?? []
        if let r = p?.repeat { parts.append(r.text) }
        if p?.url != nil { parts.append("LINK") }
        lcd.set(parts.isEmpty ? "INBOX" : parts.joined(separator: " · "))
    }

    // MARK: Layout

    /// Sizes the panel to its text, keeping the top edge fixed.
    private func layout() {
        let w = Self.width, pad = Self.pad, inner = Self.inner
        let tw = w - 2 * pad - 2 * inner
        for tv in [titleView, notesView] { tv.textContainer?.containerSize = NSSize(width: tw, height: .greatestFiniteMagnitude) }
        let titleH = max(24, titleView.fittingHeight())
        let notesH = max(20, notesView.fittingHeight())
        let screenH = 12 + titleH + 8 + notesH + 12
        let totalH = pad + screenH + Self.controlsHeight

        var frame = panel.frame
        frame.origin.y += frame.height - totalH
        frame.size = NSSize(width: w, height: totalH)
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()

        face.frame = NSRect(x: 0, y: 0, width: w, height: totalH)
        screen.frame = NSRect(x: pad, y: pad, width: w - 2 * pad, height: screenH)
        titleView.frame = NSRect(x: inner, y: 12, width: tw, height: titleH)
        notesView.frame = NSRect(x: inner, y: 12 + titleH + 8, width: tw, height: notesH)
        lcd.frame = NSRect(x: pad, y: pad + screenH + 11, width: 330, height: 24)
        layoutHint()
    }

    private func layoutHint() {
        let size = hint.frame.size
        hint.frame.origin = NSPoint(x: Self.width - Self.pad - size.width - 2, y: face.bounds.height - Self.controlsHeight + 11 + (24 - size.height) / 2)
    }
}

// MARK: Painted parts

private final class EntryPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The faceplate, or the recessed screen set into it.
private final class PlateView: NSView {
    enum Kind { case face, screen }
    let kind: Kind
    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: kind == .face ? 10 : 6, yRadius: kind == .face ? 10 : 6)
        (kind == .face ? Theme.face : Theme.screen).setFill()
        path.fill()
        (kind == .face ? Theme.groove : Theme.screenEdge).setStroke()
        path.lineWidth = 1
        path.stroke()
        if kind == .screen {
            Theme.screenEdge.withAlphaComponent(0.4).setFill()
            NSRect(x: 6, y: 1, width: bounds.width - 12, height: 1).fill()
        }
    }
}

/// A small readout window with uppercase mono text.
private final class LCDView: NSView {
    private var text = ""
    private var isError = false
    override var isFlipped: Bool { true }

    func set(_ s: String, error: Bool = false) {
        text = s.uppercased()
        isError = error
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        Theme.screen.setFill()
        path.fill()
        Theme.screenEdge.setStroke()
        path.stroke()
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Theme.mono(11, .medium), .kern: 1.0, .paragraphStyle: p,
            .foregroundColor: isError ? Theme.overdueText : Theme.screenText,
        ]
        let h = Theme.mono(11, .medium).boundingRectForFont.height
        (text as NSString).draw(in: NSRect(x: 9, y: (bounds.height - h) / 2, width: bounds.width - 18, height: h), withAttributes: attrs)
    }
}
