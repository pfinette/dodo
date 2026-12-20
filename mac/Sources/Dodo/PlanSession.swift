import AppKit
import SwiftUI

// The planning session (SPEC 3.8). Candidates on the left, the plan on the right, Commit writes `plan.set`.
// Keys are handled by one event monitor while the window is key. See `PlanSession.handle`.

private struct Moved: Codable { let todos: [Todo] }

private let rescheduleOptions: [(String, String?)] = [
    ("Tomorrow", "tomorrow"), ("Next week", "next week"), ("Next month", "next month"), ("Pick date…", nil),
]

// MARK: Model

@MainActor
final class PlanModel: ObservableObject {
    enum Pane { case candidates, plan, search }

    /// Plans today when true, tomorrow otherwise (3.81).
    @Published var forToday = false
    @Published var date = ""
    @Published var groups: [CandidateGroup] = []
    @Published var picked: [Todo] = []
    @Published private(set) var agenda: Agenda?
    /// Overdue todos that have an answer, with the label the row shows.
    @Published var decided: [String: String] = [:]
    @Published var query = "" { didSet { if query != oldValue { search() } } }
    @Published var found: [Todo]?
    @Published var pane: Pane = .candidates
    @Published var cursor: String?
    @Published var planCursor = 0
    /// Index of the highlighted reschedule choice while that menu is open.
    @Published var menu: Int?
    @Published var error: String?
    /// The latest load has landed. Until then `date` and `picked` may be empty or from the other day.
    @Published private(set) var loaded = false
    var dragging: String?
    var onClose: () -> Void = {}

    /// Plan items already done. They stay in the plan on commit, so the day's history keeps them.
    private var doneIDs: [String] = []
    /// The open picks as loaded, to tell unsaved changes from the saved plan.
    private var savedIDs: [String] = []
    /// The other day's saved plan while its picks sit here. Commit takes them off that day.
    private var source: (date: String, ids: [String])?
    /// Todos that took a decision, oldest first, so ⌘Z can clear the newest one's label.
    private var decisions: [String] = []
    /// When esc last asked before dropping unsaved picks.
    private var armed: Date?

    private let bus = Bus.shared
    private var generation = 0
    private var searchTask: Task<Void, Never>?

    // MARK: Derived

    var rows: [Todo] { found ?? groups.flatMap(\.todos) }
    var pickedIDs: Set<String> { Set(picked.map(\.id)) }
    /// Overdue todos and due waiting ones, which can take a decision (3.88).
    var overdue: [Todo] { groups.filter { $0.key == "overdue" || $0.key == "waiting" }.flatMap(\.todos) }
    func canDecide(_ t: Todo) -> Bool { overdue.contains { $0.id == t.id } }
    var cursorTodo: Todo? { rows.first { $0.id == cursor } }

    // MARK: Loading

    /// The switch moves the picks to the other day when they are unsaved or that day has no plan.
    /// Otherwise it shows that day's saved plan (3.81).
    func switchDay(today: Bool) {
        guard loaded else { return load(today: today) }
        load(today: today, carry: picked, always: picked.map(\.id) != savedIDs, from: (date, doneIDs + savedIDs))
    }

    /// Picks in `carry` replace the day's saved plan when `always` is set or that day has no open items.
    func load(today: Bool, carry: [Todo] = [], always: Bool = false, from: (date: String, ids: [String])? = nil) {
        forToday = today
        loaded = false
        agenda = nil
        generation += 1
        let gen = generation
        Task {
            do {
                let c = try await bus.call("plan.candidates", ["date": today ? "today" : "tomorrow"], as: Candidates.self)
                let p = try await bus.call("plan.show", ["date": c.date], as: Plan.self)
                guard gen == generation else { return }
                date = c.date
                groups = c.groups.filter { !$0.todos.isEmpty }
                let items = p.items.sorted { $0.rank < $1.rank }.map(\.todo)
                let open = items.filter { $0.state == "open" }
                let take = !carry.isEmpty && (always || open.isEmpty)
                savedIDs = open.map(\.id)
                picked = take ? carry : open
                source = take ? from : nil
                doneIDs = items.filter(\.isDone).map(\.id)
                planCursor = 0
                if cursor == nil || !rows.contains(where: { $0.id == cursor }) { cursor = rows.first?.id }
                loaded = true
            } catch { flash(error.localizedDescription) }
        }
        Task {
            let a = try? await bus.call("agenda", ["date": today ? "today" : "tomorrow"], as: Agenda.self)
            if gen == generation { agenda = a }
        }
    }

    private func search() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { found = nil; return }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            guard let r = try? await bus.call("search", ["q": q], as: SearchResult.self), !Task.isCancelled else { return }
            found = r.todos.filter { $0.state == "open" }
            if !(found ?? []).contains(where: { $0.id == cursor }) { cursor = found?.first?.id }
        }
    }

    func flash(_ text: String) {
        error = text
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if error == text { error = nil }
        }
    }

    // MARK: Cursor and picks

    func step(_ d: Int) {
        if pane == .plan {
            planCursor = min(max(planCursor + d, 0), max(picked.count - 1, 0))
            return
        }
        let r = rows
        guard !r.isEmpty else { return }
        let i = r.firstIndex { $0.id == cursor } ?? (d > 0 ? -1 : r.count)
        cursor = r[min(max(i + d, 0), r.count - 1)].id
    }

    func togglePick(_ t: Todo) {
        guard t.state != "waiting" else { return }
        if let i = picked.firstIndex(where: { $0.id == t.id }) { picked.remove(at: i) } else { picked.append(t) }
    }

    func removePicked() {
        guard picked.indices.contains(planCursor) else { return }
        picked.remove(at: planCursor)
        planCursor = min(planCursor, max(picked.count - 1, 0))
    }

    func movePicked(by d: Int) {
        let j = planCursor + d
        guard picked.indices.contains(planCursor), picked.indices.contains(j) else { return }
        picked.swapAt(planCursor, j)
        planCursor = j
    }

    func move(_ id: String, before target: String) {
        guard id != target, let from = picked.firstIndex(where: { $0.id == id }),
              let to = picked.firstIndex(where: { $0.id == target }) else { return }
        picked.insert(picked.remove(at: from), at: to)
        planCursor = picked.firstIndex { $0.id == id } ?? planCursor
    }

    // MARK: Overdue decisions (3.88)

    private func forget(_ t: Todo) {
        let r = rows
        if let i = r.firstIndex(where: { $0.id == t.id }), cursor == t.id {
            cursor = (i + 1 < r.count ? r[i + 1] : (i > 0 ? r[i - 1] : nil))?.id
        }
        groups = groups.map { CandidateGroup(key: $0.key, todos: $0.todos.filter { $0.id != t.id }) }.filter { !$0.todos.isEmpty }
        found = found?.filter { $0.id != t.id }
        picked.removeAll { $0.id == t.id }
        planCursor = min(planCursor, max(picked.count - 1, 0))
        decisions.append(t.id)
    }

    func decide(_ t: Todo, _ key: String) {
        guard canDecide(t) else { return }
        switch key {
        case "t": setDate(t, "today")
        case "n": run("todo.to_note", ["id": t.id]) { self.forget(t) }
        case "x": run("todo.delete", ["ids": [t.id]]) { self.forget(t) }
        case "k" where t.state == "waiting": run("todo.complete", ["ids": [t.id]]) { self.forget(t) }
        default: break
        }
    }

    /// W marks an open candidate waiting, which takes it out of planning. On a waiting todo it nudges:
    /// the todo opens again and can be picked.
    func toggleWaiting(_ t: Todo) {
        guard t.state == "waiting" else { return run("todo.wait", ["ids": [t.id]]) { self.forget(t) } }
        Task {
            do {
                guard let open = try await bus.write("todo.wait", ["ids": [t.id], "on": false], as: Moved.self).todos.first else { return }
                groups = groups.map { g in CandidateGroup(key: g.key, todos: g.todos.map { $0.id == t.id ? open : $0 }) }
                decided[t.id] = "nudge"
                decisions.append(t.id)
            } catch { flash(error.localizedDescription) }
        }
    }

    func reschedule(_ t: Todo, _ choice: Int) {
        guard let phrase = rescheduleOptions[choice].1 else { return pickDate(t) }
        setDate(t, phrase)
    }

    private func pickDate(_ t: Todo) {
        let start = Dates.iso.date(from: t.date ?? date) ?? Date()
        pickDay(start) { self.setDate(t, Dates.iso.string(from: $0)) }
    }

    private func setDate(_ t: Todo, _ phrase: String) {
        Task {
            do {
                let d = try await bus.write("todo.date", ["ids": [t.id], "date": phrase], as: Moved.self).todos.first?.date
                decided[t.id] = d.map(Dates.short) ?? "dated"
                decisions.append(t.id)
            } catch { flash(error.localizedDescription) }
        }
    }

    private func run(_ cmd: String, _ args: [String: Any], then: @escaping () -> Void) {
        Task {
            do { try await bus.write(cmd, args); then() } catch { flash(error.localizedDescription) }
        }
    }

    /// ⇧↩ in search adds the typed text as a new todo, parsed like quick entry, and picks it.
    func addNew() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        Task {
            do {
                let t = try await bus.write("todo.add", ["text": text], as: Todo.self)
                query = ""
                pane = .candidates
                if t.state == "open" { picked.append(t) } else { flash("Added, but waiting todos can't be planned") }
            } catch { flash(error.localizedDescription) }
        }
    }

    /// ⌘Z takes back the last change through the core's undo, so a deleted or moved todo comes back as a candidate.
    /// The picks stay as they are.
    func undo() {
        Task {
            do {
                let u = try await bus.write("undo", [:], as: Undone.self)
                if let id = decisions.popLast() { decided[id] = nil }
                let gen = generation
                let c = try await bus.call("plan.candidates", ["date": forToday ? "today" : "tomorrow"], as: Candidates.self)
                if gen == generation { groups = c.groups.filter { !$0.todos.isEmpty } }
                flash(u.label)
            } catch { flash(error.localizedDescription) }
        }
    }

    /// Esc closes at once unless picks are unsaved. Then a second esc within three seconds drops them.
    func mayClose() -> Bool {
        guard loaded, picked.map(\.id) != savedIDs else { return true }
        if let a = armed, Date().timeIntervalSince(a) < 3 { return true }
        armed = Date()
        flash("Press esc again to drop the picks")
        return false
    }

    // MARK: Commit

    func commit() {
        guard loaded else { return }
        let ids = picked.map(\.id)
        Task {
            do {
                try await bus.write("plan.set", ["date": date, "ids": doneIDs + ids])
                if let s = source, s.ids.contains(where: ids.contains) {
                    try await bus.write("plan.set", ["date": s.date, "ids": s.ids.filter { !ids.contains($0) }])
                }
                onClose()
            } catch { flash(error.localizedDescription) }
        }
    }
}


// MARK: Window and keys

@MainActor
final class PlanSession: NSObject, NSWindowDelegate {
    static let shared = PlanSession()

    private var window: NSWindow?
    private var model: PlanModel?
    private var monitor: Any?

    /// Wires the PLAN button and ⌘⇧I. `DODO_OPEN=plan` opens it at launch, for screenshots, and
    /// `DODO_PLAN=today` makes it plan today.
    func install() {
        Store.shared.onPlan = { [weak self] in self?.show() }
        startPromptTimer()
        if ProcessInfo.processInfo.environment["DODO_OPEN"] == "plan" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self.show(today: ProcessInfo.processInfo.environment["DODO_PLAN"] == "today")
                NSLog("Dodo plan window id \(self.window?.windowNumber ?? -1)")
            }
        }
    }

    // MARK: Daily prompt (3.82)

    private static let promptedKey = "planPromptedDay"

    /// `planTime` as minutes after midnight. Reads "HH:mm" from UserDefaults, default 20:00.
    private var promptMinute: Int {
        let text = UserDefaults.standard.string(forKey: "planTime") ?? "20:00"
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return 20 * 60 }
        return parts[0] * 60 + parts[1]
    }

    /// Opens planning for tomorrow once a day after `planTime`, if tomorrow has no plan. A timer and the
    /// wake notification both call this, so sleep never skips the prompt. A plan made elsewhere counts
    /// as tonight's prompt, so the timer stops asking.
    func checkPrompt() {
        let day = Dates.today
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        guard window == nil, (c.hour ?? 0) * 60 + (c.minute ?? 0) >= promptMinute,
              UserDefaults.standard.string(forKey: Self.promptedKey) != day,
              let d = Dates.iso.date(from: day),
              let next = Calendar.current.date(byAdding: .day, value: 1, to: d) else { return }
        Task {
            guard let plan = try? await Bus.shared.call("plan.show", ["date": Dates.iso.string(from: next)], as: Plan.self),
                  window == nil else { return }
            if plan.items.isEmpty { show(prompt: true) } else { UserDefaults.standard.set(day, forKey: Self.promptedKey) }
        }
    }

    private func startPromptTimer() {
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPrompt() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPrompt() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.checkPrompt() }
    }

    /// A `prompt` opens without taking focus, so keys typed in another app can't act on todos.
    func show(today: Bool = false, prompt: Bool = false) {
        // Any planning for tomorrow counts as tonight's prompt, so cancelling it doesn't bring it back.
        if !today { UserDefaults.standard.set(Dates.today, forKey: Self.promptedKey) }
        if let window, let model {
            if model.forToday != today { model.load(today: today) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let m = PlanModel()
        m.onClose = { [weak self] in self?.close() }
        m.load(today: today)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: NSSize(width: 920, height: 600)),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 720, height: 480)
        w.contentView = NSHostingView(rootView: PlanView(model: m))
        w.delegate = self
        w.center()
        if prompt {
            w.orderFrontRegardless()
            NSApp.requestUserAttention(.informationalRequest)
        } else {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        window = w
        model = m
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in

            // NSEvent isn't Sendable, so only a Bool leaves the main actor. handle(_:) returns e or nil.
            guard let self else { return e }
            return MainActor.assumeIsolated { self.handle(e) == nil } ? nil : e
        }
    }

    private func close() { window?.close() }

    /// The close button asks as esc does. Commit closes without asking.
    func windowShouldClose(_ sender: NSWindow) -> Bool { model?.mayClose() ?? true }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        window = nil
        model = nil
    }

    /// Returns nil when the event is consumed.
    private func handle(_ e: NSEvent) -> NSEvent? {
        guard let m = model, let w = window, e.window === w else { return e }
        let mods = e.modifierFlags.intersection([.command, .option, .shift, .control])
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let typing = w.firstResponder is NSTextView

        // Outside the search field, J and K act as ↓ and ↑.
        let code: UInt16 = !typing && mods.isEmpty && ch == "j" ? 125 : !typing && mods.isEmpty && ch == "k" ? 126 : e.keyCode

        if mods == .command {
            if code == 36 || code == 76 { m.commit(); return nil }
            if ch == "z", !typing { m.undo(); return nil }
            if ch == "f" { m.pane = .search; return nil }
            if ch == "k", !typing, m.menu == nil, m.pane == .candidates, let t = m.cursorTodo { m.decide(t, "k"); return nil }
            return e
        }

        // Reschedule menu.
        if let i = m.menu {
            switch code {
            case 53: m.menu = nil
            case 126: m.menu = max(i - 1, 0)
            case 125: m.menu = min(i + 1, rescheduleOptions.count - 1)
            case 36, 76: choose(m, i)
            default:
                if let n = Int(ch), (1...rescheduleOptions.count).contains(n) { choose(m, n - 1) }
            }
            return nil
        }

        if code == 53 {
            if typing, !m.query.isEmpty { m.query = ""; m.pane = .candidates } else if m.mayClose() { close() }
            return nil
        }

        if typing {
            if mods == .shift, code == 36 || code == 76 { m.addNew(); return nil }

            // Return, Tab and ↓ leave the field. Everything else is text.
            guard mods.isEmpty || mods == .shift, [36, 76, 48, 125].contains(code) else { return e }
            m.pane = .candidates
            dropFieldFocus()
            return nil
        }

        if code == 48 { m.pane = m.pane == .plan ? .candidates : .plan; dropFieldFocus(); return nil }

        if mods == .option, m.pane == .plan, code == 126 || code == 125 {
            m.movePicked(by: code == 126 ? -1 : 1)
            return nil
        }

        guard mods.isEmpty else { return e }
        switch code {
        case 126: m.step(-1)
        case 125: m.step(1)
        case 51, 117:
            if m.pane == .plan { m.removePicked() } else if let t = m.cursorTodo { m.decide(t, "x") }
        case 36, 76, 49:
            if m.pane == .candidates, let t = m.cursorTodo { m.togglePick(t) }
        default:
            guard m.pane == .candidates else { break }
            switch ch {
            case "t", "n": if let t = m.cursorTodo { m.decide(t, ch) }
            case "w": if let t = m.cursorTodo { m.toggleWaiting(t) }
            case "r": if let t = m.cursorTodo, m.canDecide(t) { m.menu = 0 }
            case "/": m.pane = .search
            default: break
            }
        }
        return nil
    }

    /// AppKit's own Tab handling moves focus into the search field after the monitor returns. Undo that.
    private func dropFieldFocus() {
        DispatchQueue.main.async { [weak self] in
            if let m = self?.model, m.pane != .search { self?.window?.makeFirstResponder(nil) }
        }
    }

    private func choose(_ m: PlanModel, _ i: Int) {
        m.menu = nil
        guard let t = m.cursorTodo else { return }
        m.reschedule(t, i)
    }
}

// MARK: Views

struct PlanView: View {
    @ObservedObject var model: PlanModel

    var body: some View {
        HStack(spacing: 56) {
            CandidatesScreen(m: model).frame(maxWidth: .infinity)
            PlanScreen(m: model).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 40)
        .padding(.top, 56)
        .padding(.bottom, 24)
        .overlay(alignment: .topTrailing) {
            if let e = model.error { Text(e).meta(strong: true).lineLimit(1).frame(height: 56).padding(.horizontal, 40) }
        }
        .background(Color(Theme.body))
        .ignoresSafeArea()
    }
}

/// A todo's title with its tags after it, on one line.
private struct Title: View {
    let t: Todo
    var size: CGFloat = 15
    var taken = false
    var tags = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            (Text(t.title) + Text(t.series == nil ? "" : "  ↻").font(.system(size: 12)).foregroundColor(Color(Theme.soft)))
                .font(.sans(size))
                .foregroundStyle(Color(taken ? Theme.soft : Theme.ink))
                .lineLimit(1)
                .layoutPriority(1)
            if tags, !t.tags.isEmpty { Text(t.tags.joined(separator: ", ")).meta().lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    /// The cursor's fill, which reaches a little past the text.
    func cursor(_ on: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(Color(on ? Theme.sel : .clear)).padding(.horizontal, -10))
            .contentShape(Rectangle())
    }
}

struct CandidatesScreen: View {
    @ObservedObject var m: PlanModel
    @FocusState private var typing: Bool

    private static let names = [
        "dated": "On the day", "overdue": "Late", "waiting": "Waiting", "inbox": "Inbox", "rest": "Everything else",
    ]

    private func name(_ key: String) -> String {
        key == "carried" ? (m.forToday ? "Carried over" : "Unfinished today") : (Self.names[key] ?? key)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 16) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if let found = m.found {
                                if found.isEmpty { empty("No open todo matches") }
                                ForEach(found) { row($0) }
                            } else {
                                ForEach(m.groups, id: \.key) { g in
                                    Text(name(g.key)).meta().padding(.leading, Layout.marker).frame(height: 28)
                                        .padding(.top, g.key == m.groups.first?.key ? 0 : 16)
                                    ForEach(g.todos) { row($0) }
                                }
                                if m.groups.isEmpty { empty("Nothing to pick from") }
                            }
                        }
                        // Room for the cursor's fill, which the scroll view would clip.
                        .padding(.horizontal, 10)
                    }
                    .scrollIndicators(.never)
                    .padding(.horizontal, -10)
                    .onChange(of: m.cursor) { _, id in if let id { proxy.scrollTo(id) } }
                }
                searchField
            }
            if let i = m.menu { menu(i) }
        }
        .onChange(of: m.pane) { _, p in typing = p == .search }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.sans(15)).foregroundStyle(Color(Theme.soft)).frame(height: 34)
    }

    private func row(_ t: Todo) -> some View {
        let n = m.picked.firstIndex { $0.id == t.id }.map { $0 + 1 }
        let on = m.cursor == t.id && m.pane != .plan
        return CandidateRow(t: t, pick: n, keys: on && m.pane == .candidates && m.canDecide(t) && m.decided[t.id] == nil, decision: m.decided[t.id])
            .cursor(on)
            .id(t.id)
            .onTapGesture(count: 2) { m.cursor = t.id; m.togglePick(t) }
            .onTapGesture { m.cursor = t.id; if m.pane == .plan { m.pane = .candidates } }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            PlainField(hint: "Search, or type a new todo", text: $m.query)
                .font(.sans(15)).foregroundStyle(Color(Theme.ink)).focused($typing)
            if !m.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { m.addNew() } label: { Text("⇧Return adds it").meta() }
                    .buttonStyle(.plain)
                    .help("Add as a new todo and pick it")
            }
        }
        .frame(height: 28)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { m.pane = .search })
    }

    private func menu(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rescheduleOptions.enumerated()), id: \.offset) { i, o in
                HStack {
                    Text(o.0).font(.sans(13)).foregroundStyle(Color(Theme.ink))
                    Spacer(minLength: 24)
                    Text("\(i + 1)").meta()
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color(i == index ? Theme.sel : .clear)))
                .contentShape(Rectangle())
                .onTapGesture { m.menu = nil; if let t = m.cursorTodo { m.reschedule(t, i) } }
            }
        }
        .padding(5)
        .frame(width: 200)
        .background(Color(Theme.body))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(Theme.edge), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

private struct CandidateRow: View {
    let t: Todo
    let pick: Int?
    let keys: Bool
    let decision: String?

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let pick { Text("\(pick)").font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink)).fixedSize() } else { Ring(waiting: t.state == "waiting") }
            }
            .frame(width: 14)
            .frame(width: Layout.marker, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Title(t: t, taken: pick != nil, tags: !keys)
                if keys {
                    hints
                } else if let decision {
                    Text(decision).meta(strong: true).fixedSize()
                } else if let fact = t.fact(done: false, time: nil) {
                    Text(fact.text).meta(late: fact.late).fixedSize()
                }
            }
        }
        .frame(height: 34)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(t.title)
    }

    /// The keys that settle a late or due waiting todo.
    private var hints: some View {
        HStack(spacing: 10) {
            ForEach(t.state == "waiting" ? ["⌘K got it", "W nudge", "R wait on"] : ["T today", "R later", "N note", "⌫ delete"], id: \.self) { s in
                let parts = s.split(separator: " ", maxSplits: 1)
                Text("\(Text(parts[0]).foregroundColor(Color(Theme.ink))) \(String(parts[1]))").meta().fixedSize()
            }
        }
    }
}

struct PlanScreen: View {
    @ObservedObject var m: PlanModel

    var body: some View {
        let n = m.picked.count
        VStack(spacing: 0) {
            HStack {
                Text(Dates.full(m.date)).font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink))
                Spacer()
                if let a = m.agenda { Text(DayStrip.openLabel(a)).font(.sans(15)).foregroundStyle(Color(Theme.soft)) }
            }
            .lineLimit(1)
            .frame(height: 28)
            if let a = m.agenda { DayStrip(agenda: a).padding(.top, 8) }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(m.picked.enumerated()), id: \.element.id) { i, t in step(i, t) }
                    if n < 6 { ForEach(n..<6, id: \.self) { i in number(i + 1).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading) } }
                    if n > 6 {
                        Text("More than six steps make a heavy day.").meta()
                            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).padding(.leading, Layout.marker)
                    }
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.never)
            .padding(.horizontal, -10)
            .padding(.top, 14)
            .onDrop(of: [.text], isTargeted: nil) { _ in m.dragging = nil; return true }
            HStack(spacing: 8) {
                PositionSwitch(options: ["Today", "Tomorrow"], selected: m.forToday ? 0 : 1) { m.switchDay(today: $0 == 0) }
                Spacer(minLength: 0)
                KeyButton(title: "Cancel", help: "Esc") { m.onClose() }
                KeyButton(title: "Commit", help: "⌘↩", enabled: m.loaded) { m.commit() }
            }
            .padding(.top, 16)
        }
    }

    private func number(_ n: Int, size: CGFloat = 15) -> some View {
        Text("\(n)").font(.sans(size)).foregroundStyle(Color(size > 15 ? Theme.ink : Theme.soft)).fixedSize()
            .frame(width: 14).frame(width: Layout.marker, alignment: .leading)
    }

    /// One line of the plan. The first is the headline, as it will be in Today.
    private func step(_ i: Int, _ t: Todo) -> some View {
        let size: CGFloat = i == 0 ? 22 : 15
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            number(i + 1, size: size)
            Title(t: t, size: size, tags: false)
        }
        .frame(height: i == 0 ? 56 : 34)
        .cursor(m.pane == .plan && m.planCursor == i)
        .onTapGesture { m.planCursor = i; m.pane = .plan }
        .onDrag { m.dragging = t.id; return NSItemProvider(object: t.id as NSString) }
        .onDrop(of: [.text], delegate: ReorderDrop(m: m, target: t.id))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(i + 1). \(t.title)")
    }
}

private struct ReorderDrop: DropDelegate {
    let m: PlanModel
    let target: String

    func dropEntered(info: DropInfo) {
        if let id = m.dragging { withAnimation(.easeOut(duration: 0.12)) { m.move(id, before: target) } }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { m.dragging = nil; return true }
}
