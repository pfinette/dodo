import AppKit
import Combine
import SwiftUI

// The command palette (⌘P) and search (⌘F). One floating panel with one field. Results come from
// the core's `search`, plus commands matched by name. Keys are handled by an event monitor while it is key.

struct PaletteItem: Identifiable {
    let id: String
    let title: String
    let meta: String
    let run: () -> Void
}

enum PaletteEntry: Identifiable {
    case header(String)
    case item(PaletteItem)

    var id: String {
        switch self {
        case .header(let s): return "h:" + s
        case .item(let i): return i.id
        }
    }
}

@MainActor
final class PaletteModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { refresh() } } }
    @Published private(set) var entries: [PaletteEntry] = []
    @Published var selected = 0
    @Published var focusTick = 0
    var commandsFirst = true
    var onRun: () -> Void = {}

    private var todos: [Todo] = []
    private var notes: [Note] = []
    private var searchTask: Task<Void, Never>?

    var items: [PaletteItem] { entries.compactMap { if case .item(let i) = $0 { return i } else { return nil } } }

    func reset(commandsFirst: Bool) {
        self.commandsFirst = commandsFirst
        todos = []; notes = []
        searchTask?.cancel()
        if query.isEmpty { refresh() } else { query = "" }
    }

    func move(_ d: Int) {
        let n = items.count
        guard n > 0 else { return }
        selected = min(max(selected + d, 0), n - 1)
    }

    func runSelected() {
        let list = items
        guard list.indices.contains(selected) else { return }
        onRun()
        list[selected].run()
    }

    // MARK: Search

    var words: [String] { query.lowercased().split(separator: " ").map(String.init) }

    private func refresh() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)

        // Hits for the previous query would be stale, and Return could run one.
        todos = []
        notes = []
        if q.isEmpty { rebuild(); return }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            guard let r = try? await Bus.shared.call("search", ["q": q], as: SearchResult.self), !Task.isCancelled else { return }
            todos = r.todos
            notes = r.notes
            rebuild(keepSelection: true)
        }
        // Commands and tags answer at once while the core is still searching.
        rebuild()
    }

    /// `keepSelection` holds the cursor where it is when results land after typing stopped.
    private func rebuild(keepSelection: Bool = false) {
        let store = Store.shared
        let cmds = commands(store).filter { c in words.allSatisfy { c.title.lowercased().contains($0) } }
        let q = words
        let tagHits = q.isEmpty ? [] : store.tags.filter { t in q.allSatisfy { t.name.lowercased().contains($0) } }.prefix(4).map { t in
            PaletteItem(id: "tag:\(t.name)", title: t.name, meta: "") { store.current = .tag(t.name) }
        }
        let todoHits = todos.prefix(10).map { t in
            PaletteItem(id: "todo:\(t.id)", title: t.title, meta: Self.meta(t)) { Self.reveal(t) }
        }
        let noteHits = notes.prefix(5).map { n in
            let first = n.body.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return PaletteItem(id: "note:\(n.id)", title: n.title.isEmpty ? first : n.title, meta: "") { Self.reveal(note: n) }
        }
        var out: [PaletteEntry] = []
        func section(_ name: String, _ list: [PaletteItem]) {
            guard !list.isEmpty else { return }
            out.append(.header(name))
            out.append(contentsOf: list.map { .item($0) })
        }
        let shownCmds = q.isEmpty ? (commandsFirst ? cmds : []) : Array(cmds.prefix(8))
        if commandsFirst { section("Commands", shownCmds) }
        section("Todos", Array(todoHits))
        section("Notes", Array(noteHits))
        section("Tags", Array(tagHits))
        if !commandsFirst { section("Commands", shownCmds) }
        entries = out
        selected = keepSelection ? min(selected, max(0, items.count - 1)) : 0
    }

    private static func meta(_ t: Todo) -> String {
        if t.isDone { return "Logbook" }
        if t.state == "waiting" { return "Waiting" + (t.date.map { ", back \(Dates.short($0))" } ?? "") }
        return t.date.map(Dates.day) ?? (t.tags.isEmpty ? "Inbox" : t.tags.joined(separator: ", "))
    }

    // MARK: Jumping

    private static func view(for t: Todo) -> ViewKind {
        if t.isDone { return .logbook }
        if t.state == "waiting" { return .waiting }
        if let d = t.date { return d <= Dates.today ? .today : .scheduled }
        if t.tags.isEmpty { return .inbox }
        return .anytime
    }

    /// Shows `t` in its view. `open` unfolds it too.
    static func reveal(_ t: Todo, open: Bool = false) {
        let s = Store.shared
        if let f = s.focus, !t.tags.contains(f) { s.setFocus(nil) }
        go(view(for: t), select: t.id, open: open)
    }

    private static func reveal(note n: Note) {
        Store.shared.setShowArchived(n.archived)
        go(.notes, select: n.id)
    }

    /// Switches view, then selects the row once it loads.
    private static func go(_ kind: ViewKind, select id: String, open: Bool = false) {
        let s = Store.shared
        if s.current == kind { s.reload() } else { s.current = kind }
        Task {
            for _ in 0..<20 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if s.current == kind, s.rows.contains(where: { $0.selectableID == id }) {
                    s.selection = [id]
                    if open, s.detailID != id { s.openDetail() }
                    return
                }
            }
        }
    }

    // MARK: Commands

    private func commands(_ s: Store) -> [PaletteItem] {
        var out: [PaletteItem] = []
        func add(_ title: String, _ meta: String = "", _ run: @escaping () -> Void) {
            out.append(PaletteItem(id: "cmd:\(title)", title: title, meta: meta, run: run))
        }
        let n = s.selectedTodos.count
        if n > 0 {
            let sel = n == 1 ? "" : "\(n) selected"
            let key = { (k: String) in n == 1 ? k : "\(sel), \(k)" }
            add("Complete", key("⌘K")) { s.complete() }
            add("Date Today", key("⌘T")) { s.setDate("today") }
            add("Reschedule: Tomorrow", sel) { s.setDate("tomorrow") }
            add("Reschedule: Next Week", sel) { s.setDate("next week") }
            add("Reschedule: Next Month", sel) { s.setDate("next month") }
            let waiting = s.selectedTodos.allSatisfy { $0.state == "waiting" }
            add(waiting ? "Open Again" : "Mark Waiting", key("⌘⇧K")) { s.toggleWaiting() }
            add("Move to Notes", sel) { s.toNote() }
            add("Delete", key("⌫")) { s.delete() }
        }
        add("New Todo") { s.onNewTodo() }
        add("New Note", "⌘N") { s.current = .notes; s.newItem() }
        add("Plan Tomorrow", "⌘⇧I") { PlanSession.shared.show() }
        add("Show Week", "⌘0") { s.onWeek() }
        add("Show Projects", "⌘J") { s.onProjects() }
        add("Plan Today") { PlanSession.shared.show(today: true) }
        for (i, k) in ViewKind.builtins.enumerated() { add("Go to \(k.title)", "⌘\(ViewKind.key(i))") { s.current = k } }
        for t in s.pinnedTags { add("Go to \(t.name)") { s.current = .tag(t.name) } }
        if s.focus != nil { add("Focus off") { s.setFocus(nil) } }
        for t in s.tags where t.name != s.focus { add("Focus on \(t.name)") { s.setFocus(t.name) } }
        add("Undo", "⌘Z") { s.undo() }
        add("Keyboard Shortcuts", "⌘/") { s.showKeys = true }
        return out
    }
}

// MARK: Panel

private final class PalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class Palette: NSObject, NSWindowDelegate {
    static let shared = Palette()

    private static let width: CGFloat = 640
    private static let rowHeight: CGFloat = 32
    private static let headerHeight: CGFloat = 42
    private static let maxList: CGFloat = 340

    private let model = PaletteModel()
    private var panel: PalettePanel?
    private var monitor: Any?
    private var resizing: Any?

    /// Wires ⌘F and the SEARCH button. `DODO_OPEN=palette|search` opens it at launch, `DODO_TYPE` fills the field.
    func install() {
        Store.shared.onSearch = { [weak self] in self?.show(commands: false) }
        let env = ProcessInfo.processInfo.environment
        if let mode = env["DODO_OPEN"], mode == "palette" || mode == "search" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self.show(commands: mode == "palette")
                if let q = env["DODO_TYPE"] { self.model.query = q }
                NSLog("Dodo palette window id \(self.panel?.windowNumber ?? -1) key \(self.panel?.isKeyWindow ?? false) fr \(String(describing: self.panel?.firstResponder))")
            }
        }
    }

    func show(commands: Bool = true) {
        if panel?.isVisible == true { hide(); if model.commandsFirst == commands { return } }
        model.reset(commandsFirst: commands)
        model.onRun = { [weak self] in self?.hide() }
        let p = panel ?? makePanel()
        panel = p
        fit()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vis = screen?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: vis.midX - Self.width / 2, y: vis.maxY - vis.height * 0.2))
        }
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.focusTick += 1
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in

            // NSEvent isn't Sendable, so only a Bool leaves the main actor. handle(_:) returns e or nil.
            guard let self else { return e }
            return MainActor.assumeIsolated { self.handle(e) == nil } ? nil : e
        }
        resizing = model.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.fit() } }
    }

    private func makePanel() -> PalettePanel {
        let p = PalettePanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 100),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: PaletteView(model: model))
        return p
    }

    private func hide() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        resizing = nil
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { if panel?.isVisible == true { hide() } }

    /// Sizes the panel to the field plus the visible results, keeping its top edge fixed.
    private func fit() {
        guard let p = panel else { return }
        let h = 24 + 30 + (model.entries.isEmpty ? 24 : Self.listHeight(model.entries))
        var f = p.frame
        f.origin.y += f.height - h
        f.size.height = h
        p.setFrame(f, display: true)
    }

    static func listHeight(_ entries: [PaletteEntry]) -> CGFloat {
        let total = entries.reduce(CGFloat(16)) { sum, e in
            if case .header = e { return sum + headerHeight }
            return sum + rowHeight
        }
        return min(maxList, total)
    }

    private func handle(_ e: NSEvent) -> NSEvent? {
        guard e.window === panel else { return e }
        let mods = e.modifierFlags.intersection([.command, .option, .shift, .control])
        switch e.keyCode {
        case 53: hide()
        case 125: model.move(1)
        case 126: model.move(-1)
        case 36, 76: model.runSelected()
        default:
            // ⌃N and ⌃P move too, as in any menu.
            if mods == .control, let c = e.charactersIgnoringModifiers, c == "n" || c == "p" { model.move(c == "n" ? 1 : -1); return nil }
            return e
        }
        return nil
    }
}

// MARK: View

struct PaletteView: View {
    @ObservedObject var model: PaletteModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            PlainField(hint: model.commandsFirst ? "Type a command or search" : "Search todos, notes and tags", text: $model.query)
                .font(.sans(22))
                .foregroundStyle(Color(Theme.ink))
                .focused($focused)
                .padding(.horizontal, 28)
                .frame(height: 30)
                .padding(.top, 24)
                .padding(.bottom, model.entries.isEmpty ? 24 : 0)
            if !model.entries.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(model.entries) { entry in
                                switch entry {
                                case .header(let s):
                                    Text(s).meta().padding(.horizontal, 28).padding(.bottom, 6)
                                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .bottomLeading)
                                case .item(let item):
                                    row(item)
                                }
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: model.selected) { _, _ in
                        if let id = model.items[safe: model.selected]?.id { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .background(Color(Theme.body))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(Theme.edge), lineWidth: 1))
        .onAppear { focused = true }
        .onChange(of: model.focusTick) { _, _ in focused = true }
    }

    private func row(_ item: PaletteItem) -> some View {
        let on = model.items[safe: model.selected]?.id == item.id
        return HStack(spacing: 12) {
            Text(Self.marked(item.title, model.words)).font(.sans(15)).foregroundStyle(Color(Theme.ink)).lineLimit(1)
            Spacer(minLength: 0)
            Text(item.meta).meta().lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(on ? Theme.sel : .clear)))
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
        .onTapGesture { model.selected = model.items.firstIndex { $0.id == item.id } ?? 0; model.runSelected() }
        .id(item.id)
    }

    /// The title with the typed words in semibold.
    static func marked(_ title: String, _ words: [String]) -> AttributedString {
        var out = AttributedString(title)
        for w in words {
            if let r = out.range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) { out[r].font = Font(Theme.sans(15, .semibold)) }
        }
        return out
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
