import AppKit
import Carbon.HIToolbox
import SwiftUI

// Quick entry. A floating panel opened by the global hotkey ⌃Space.
// Wire it in the app with `QuickEntry.shared.install()` at launch and `QuickEntry.shared.show()` for ⌘N.

@MainActor
final class QuickEntry: NSObject, NSWindowDelegate, NSTextViewDelegate {
    static let shared = QuickEntry()

    /// Clicking away saves a non-empty entry (SPEC 3.15). Esc always discards.
    var saveOnClickAway = true

    private static let width: CGFloat = 640
    private static let pad: CGFloat = 12
    private static let inner: CGFloat = 14
    private static let controlsHeight: CGFloat = 46

    private let panel = EntryPanel()
    private let face = PlateView(kind: .face)
    private let screen = PlateView(kind: .screen)
    private let titleView = WoprTextView.make(font: Theme.sans(17), markdown: false)
    private let notesView = WoprTextView.make(font: Theme.sans(13), markdown: true)
    private let lcd = LCDView()
    private let hint = NSTextField(labelWithString: "")

    private var hotKey: EventHotKeyRef?
    private var parseTask: Task<Void, Never>?
    private var lastParse: ParseResult?
    private var busy = false
    private var dismissing = false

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
        if status != noErr { NSLog("WOPR: ⌃Space registration failed (\(status))") }
    }

    func toggle() {
        panel.isVisible ? dismiss(waitForFetch: false) : show()
    }

    // MARK: Show and hide

    func show(text: String = "", notes: String = "") {
        titleView.string = text
        notesView.string = notes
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
    }

    private func dismiss(waitForFetch: Bool) {
        if saveOnClickAway { save(waitForFetch: waitForFetch) } else { hide() }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible, !dismissing, !busy else { return }
        dismiss(waitForFetch: false)
    }

    // MARK: Save

    /// Return and ⌘↩ wait for a pasted URL's title. Click-away doesn't, since the panel is no longer key.
    private func save(waitForFetch: Bool) {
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
                    lcd.set("ERR " + error.localizedDescription, error: true)
                }
            }
        } else {
            hide()
            Task {
                do { try await Bus.shared.write("todo.add", args) } catch {
                    // Put the text back so a failed save loses nothing.
                    show(text: title, notes: notes)
                    lcd.set("ERR " + error.localizedDescription, error: true)
                }
            }
        }
    }

    // MARK: Keys

    private func titleKey(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch e.keyCode {
        case 53: hide()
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
        case 53: hide()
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

    private static let isoDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE d MMM"
        return f
    }()

    private func setReadout(_ p: ParseResult?) {
        var parts: [String] = []
        if let d = p?.date, let date = Self.isoDate.date(from: d) { parts.append(Self.shortDate.string(from: date)) }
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

// MARK: Debug harness

#if DEBUG

/// Opens one component on its own. Run with `WOPR_DEMO=quickentry` or `WOPR_DEMO=notes`.
/// Extra env: `WOPR_APPEARANCE=dark|light`, `WOPR_DEMO_TYPE=<text typed into quick entry>`, `WOPR_DEMO_NOTES=<text>`.
@MainActor
enum Demo {
    static var requested: String? { ProcessInfo.processInfo.environment["WOPR_DEMO"] }

    private static let sample = """
    # Marco and the IMSAI token

    Marco asked whether the token can be rotated **without downtime**. *Short answer is yes*, if the new one is added first.

    - Issue it from imsai.example.net/admin/tokens
    - Send it to marco@example.com over `Signal`, never email
    - Revoke the old one after he confirms

    > Rotate, then revoke. Never the other way round.

    ## Contacts
    Call +1 415 555 0134 or read [the runbook](https://example.com/runbook). Spelling: teh 🦊 quick brown fox 🦊 ok
    """

    /// Call early in `main`. Returns true when a demo took over and the caller should stop.
    static func runIfRequested() -> Bool {
        guard let kind = requested else { return false }
        setlinebuf(stdout)
        let env = ProcessInfo.processInfo.environment
        let app = NSApplication.shared
        // WOPR_DEMO_REGULAR=1 gives quick entry the activation policy and a main window like the real app.
        app.setActivationPolicy(kind == "quickentry" && env["WOPR_DEMO_REGULAR"] == nil ? .accessory : .regular)
        switch env["WOPR_APPEARANCE"] {
        case "dark": app.appearance = NSAppearance(named: .darkAqua)
        case "light": app.appearance = NSAppearance(named: .aqua)
        default: break
        }
        switch kind {
        case "quickentry": quickEntry(env)
        case "notes": notes()
        case "host": host()
        default: return false
        }
        app.run()
        return true
    }

    private static func quickEntry(_ env: [String: String]) {
        if env["WOPR_DEMO_REGULAR"] != nil {
            let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 500, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "WOPR main window"
            w.makeKeyAndOrderFront(nil)
            demoWindows.append(w)
        }
        QuickEntry.shared.install()
        let delay = Double(env["WOPR_DEMO_DELAY"] ?? "") ?? 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            QuickEntry.shared.show()
            let panel = NSApp.windows.first { $0 is NSPanel }
            print("panel window id \(panel?.windowNumber ?? -1), key \(panel?.isKeyWindow ?? false), responder \(String(describing: panel?.firstResponder.map { type(of: $0) }))")
            if let typed = env["WOPR_DEMO_TYPE"], let tv = panel?.firstResponder as? NSTextView {
                var t = 0.0
                for ch in typed {
                    t += 0.03
                    DispatchQueue.main.asyncAfter(deadline: .now() + t) { tv.insertText(String(ch), replacementRange: tv.selectedRange()) }
                }
            }
            if let notes = env["WOPR_DEMO_NOTES"], let tv = (panel?.contentView?.subviews.first?.subviews.last as? NSTextView) {
                tv.string = notes
                tv.didChangeText()
            }
        }
    }

    private static func notes() {
        struct Host: View {
            @State var text = Demo.sample
            var body: some View {
                NotesEditor(text: $text).padding(20).frame(width: 560).background(Color(Theme.screen))
            }
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: Host()))
        window.title = "Notes demo"
        window.setContentSize(NSSize(width: 560, height: 420))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        print("window id \(window.windowNumber)")
        demoWindows.append(window)
    }

    /// A plain window that goes full screen, standing in for another app.
    private static func host() {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 900, height: 600),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Fake full-screen app"
        window.contentView = NSHostingView(rootView: Color.blue.opacity(0.3).overlay(Text("OTHER APP").font(.largeTitle)))
        window.collectionBehavior = [.fullScreenPrimary]
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.toggleFullScreen(nil)
        demoWindows.append(window)
    }

    private static var demoWindows: [NSWindow] = []
}

#endif
