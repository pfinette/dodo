import AppKit
import EventKit
import SwiftUI

// What the main window shows, and every action on it. Reads and writes go through Bus.

enum ViewKind: Hashable {
    case inbox, today, scheduled, anytime, waiting, untagged, notes, logbook, trash
    case tag(String)

    static let builtins: [ViewKind] = [.inbox, .today, .scheduled, .anytime, .waiting, .untagged, .notes, .logbook, .trash]

    /// The ⌘-key for the view at `index` in `builtins`: 1 to 9, then 0.
    static func key(_ index: Int) -> String { index < 9 ? "\(index + 1)" : "0" }

    /// The `view` command's name for this view.
    var name: String {
        switch self {
        case .tag(let t): return "tag:\(t)"
        case .inbox: return "inbox"
        case .today: return "today"
        case .scheduled: return "scheduled"
        case .anytime: return "anytime"
        case .waiting: return "waiting"
        case .untagged: return "untagged"
        case .notes: return "notes"
        case .logbook: return "logbook"
        case .trash: return "trash"
        }
    }

    var title: String {
        if case .tag(let t) = self { return t }
        return name.capitalized
    }

    var glyph: String {
        switch self {
        case .inbox: return "▢"
        case .today: return "★"
        case .scheduled: return "▦"
        case .anytime: return "≡"
        case .waiting: return "◌"
        case .untagged: return "∅"
        case .notes: return "✎"
        case .logbook: return "✓"
        case .trash: return "✕"
        case .tag: return ""
        }
    }
}

/// One line of the list.
enum Row: Hashable {
    case head(title: String, sub: String?, done: Int, total: Int)
    case header(title: String, right: String?)
    case todo(Todo, slot: Int?, next: Bool, done: Bool, indent: Bool, time: String?)
    case note(Note)
    case noteHead(count: Int, archived: Bool)
    case noteDetail(Note)
    case message(String, String?)
    case detail(Todo)

    /// The id a selection tracks. Nil for rows that can't be selected.
    var selectableID: String? {
        switch self {
        case .todo(let t, _, _, _, _, _): return t.id
        case .note(let n): return n.id
        default: return nil
        }
    }
}

enum Dates {
    static let iso: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    /// "Wed 25 Nov".
    static let human: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "EEE d MMM"
        return f
    }()
    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let pinned = ProcessInfo.processInfo.environment["DOIT_TODAY"]
    static var today: String { pinned ?? iso.string(from: Date()) }

    /// "Wed 25 Nov 2027" for a date in another year.
    static let humanYear: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "EEE d MMM yyyy"
        return f
    }()

    /// "Wed 25 Nov" for an ISO date, with the year when it isn't this year. The input if it doesn't parse.
    static func day(_ s: String) -> String { iso.date(from: s).map(label) ?? s }

    private static func label(_ d: Date) -> String {
        let sameYear = iso.date(from: today).map { Calendar.current.isDate($0, equalTo: d, toGranularity: .year) } ?? true
        return (sameYear ? human : humanYear).string(from: d)
    }

    static func heading(_ s: String) -> String {
        guard let d = iso.date(from: s), let t = iso.date(from: today) else { return s }
        let days = Calendar.current.dateComponents([.day], from: t, to: d).day ?? 0
        let base = label(d)
        switch days {
        case 0: return "Today · \(base)"
        case 1: return "Tomorrow · \(base)"
        default: return base
        }
    }

    /// "Today", "Tomorrow" or "Wed 25 Nov", for a row's right-hand column.
    static func short(_ s: String) -> String {
        heading(s).components(separatedBy: " · ").first ?? s
    }

    static func todayLabel() -> String {
        iso.date(from: today).map { human.string(from: $0) } ?? today
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    // Hooks for the windows other code owns. Defaults do nothing.
    var onNewTodo: () -> Void = {}
    var onSearch: () -> Void = {}
    var onPlan: () -> Void = {}

    private let bus = Bus.shared

    @Published var current: ViewKind = .today {
        didSet {
            guard oldValue != current else { return }
            detailID = nil
            selection = []
            lingering.removeAll()
            reload()
        }
    }
    @Published private(set) var rows: [Row] = []
    @Published private(set) var counts: Counts?
    @Published private(set) var tags: [Tag] = []
    @Published private(set) var focus: String?
    @Published var selection: [String] = []
    /// The todo or note whose detail is open. The detail view is hosted by `DetailHost`.
    @Published var detailID: String?
    @Published var showKeys = false
    @Published private(set) var showArchived = false
    /// `detailID` of a note that doesn't exist yet. It is created on its first commit.
    static let draftID = "new"
    @Published private(set) var lastPull: Date?

    /// Whole minutes since the last phone pull, or nil before the first.
    var minutesSincePull: Int? { lastPull.map { Int(Date().timeIntervalSince($0) / 60) } }
    @Published private(set) var status: String?

    private var todos: [Todo] = []
    private var plan: [PlanItem] = []
    private var notes: [Note] = []
    private var lingering: [String: (todo: Todo, index: Int)] = [:]

    /// Card text whose save failed after its card closed, by todo or note id. The card takes it back
    /// when it opens again. `body` is a todo's notes or a note's body.
    private var unsaved: [String: (title: String?, body: String?)] = [:]
    private var loading = false
    private var dirty = false

    // NSMenuItem holds its target weakly, so the menu's owner must outlive it.
    private let popMenu = PopMenu()

    private init() {
        NotificationCenter.default.addObserver(forName: .coreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload(); self?.pull() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Timers stand still while the Mac sleeps, so the day may have changed without the midnight reload.
            MainActor.assumeIsolated { self?.reload(); self?.pull(); self?.scheduleMidnight() }
        }

        // Fires when an iCloud sync lands in the Mac's Reminders store, which can be seconds after a pull asked for it.
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: reminders, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pull(force: true) }
        }
        scheduleMidnight()
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pull() }
        }
        reload()
        pull()
    }

    // MARK: Derived

    var letters: [String: String] {
        Dictionary(uniqueKeysWithValues: tags.compactMap { t in t.letter.flatMap { $0.isEmpty ? nil : (t.name, $0) } })
    }

    var pinnedTags: [Tag] {
        tags.filter { $0.pinned }.sorted { $0.sort < $1.sort }
    }

    func count(for kind: ViewKind) -> Int? {
        guard let c = counts else { return nil }
        switch kind {
        case .inbox: return c.inbox
        case .today: return c.today
        case .scheduled: return c.scheduled
        case .anytime: return c.anytime
        case .waiting: return c.waiting
        case .untagged: return c.untagged
        case .notes: return c.notes
        case .logbook, .trash: return nil
        case .tag(let t): return c.tags[t] ?? tags.first { $0.name == t }?.count
        }
    }

    private var planIDs: [String] { plan.sorted { $0.rank < $1.rank }.map(\.todo.id) }

    var selectedTodos: [Todo] {
        let byID = Dictionary((todos + plan.map(\.todo)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let picked = Set(selection)
        return rowIDs.filter(picked.contains).compactMap { byID[$0] }
    }

    private var rowIDs: [String] { rows.compactMap(\.selectableID) }

    // MARK: Loading

    func reload() {
        if loading { dirty = true; return }
        loading = true
        Task {
            repeat {
                dirty = false
                await fetch()
            } while dirty
            loading = false
        }
    }

    private func fetch() async {
        let kind = current
        var args: [String: Any] = [:]
        if let f = focus { args["tags"] = [f] }
        do {
            let c = try await bus.call("counts", args, as: Counts.self)
            let t = try await bus.call("tag.list", [:], as: [Tag].self)
            var newTodos: [Todo] = [], newPlan: [PlanItem] = [], newNotes: [Note] = []
            if kind == .notes {
                newNotes = try await bus.call("note.list", ["archived": showArchived], as: [Note].self)
            } else {
                var a = args
                a["name"] = kind.name
                let v = try await bus.call("view", a, as: ViewResult.self)
                newTodos = v.todos
                newPlan = v.plan ?? []
            }
            guard kind == current else { return }
            counts = c
            tags = t
            todos = newTodos
            plan = newPlan
            notes = newNotes
            rebuild()
        } catch {
            flash(error.localizedDescription)
        }
    }

    func setFocus(_ tag: String?) {
        guard focus != tag else { return }
        focus = tag
        reload()
    }

    private var pulling = false
    private let reminders = EKEventStore()

    /// Imports the open reminders on the Doit list, then deletes them. Switching back to the app
    /// pulls at most once a minute; `force` skips that limit. Imports reach the views through serve's
    /// change event.
    func pull(force: Bool = false) {

        // A dev run's scratch database must never drain the real list.
        guard ProcessInfo.processInfo.environment["DOIT_DB"] == nil else { return }
        guard !pulling, force || (lastPull.map { Date().timeIntervalSince($0) >= 60 } ?? true) else { return }
        pulling = true
        reminders.requestFullAccessToReminders { granted, _ in
            Task { @MainActor in
                guard granted else {
                    self.pulling = false
                    self.flash("NO REMINDERS ACCESS")
                    return
                }

                // The Mac's store syncs with iCloud only when asked. The store-changed observer pulls again once it lands.
                self.reminders.refreshSourcesIfNecessary()
                self.fetchCaptures()
            }
        }
    }

    private func fetchCaptures() {

        // No Doit list yet is quiet, the way an unset-up phone capture should be.
        guard let list = reminders.calendars(for: .reminder).first(where: { $0.title == "Doit" }) else {
            pulling = false
            return
        }
        let open = reminders.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        reminders.fetchReminders(matching: open) { found in
            let (ids, args) = Store.captureArgs(found ?? [])
            Task { @MainActor in self.importCaptures(ids, args) }
        }
    }

    /// The ids and `capture.import` args for `found`. EventKit calls back on its own queue, and a
    /// closure written inside this main-actor class traps there, so the conversion lives here.
    nonisolated private static func captureArgs(_ found: [EKReminder]) -> ([String], String) {
        let items = found.map { r -> [String: Any] in
            let text = [r.title ?? "", r.notes ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            var item: [String: Any] = ["id": r.calendarItemIdentifier, "text": text]
            if let d = r.creationDate { item["created_at"] = Int64(d.timeIntervalSince1970 * 1000) }
            return item
        }
        let args = String(decoding: (try? JSONSerialization.data(withJSONObject: ["items": items])) ?? Data(), as: UTF8.self)
        return (found.map(\.calendarItemIdentifier), args)
    }

    /// Runs `doit raw capture.import` as its own process, so a slow page-title fetch never stalls `serve`.
    private func importCaptures(_ ids: [String], _ args: String) {
        guard !ids.isEmpty else {
            pulling = false
            lastPull = Date()
            return
        }
        let bin = Bus.binary()
        Task.detached {
            let p = Process()
            p.executableURL = bin
            p.arguments = ["raw", "capture.import", "-"]
            let input = Pipe()
            p.standardInput = input
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            let ok = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                p.terminationHandler = { cont.resume(returning: $0.terminationStatus == 0) }
                do { try p.run() } catch {
                    p.terminationHandler = nil
                    cont.resume(returning: false)
                    return
                }

                // A hung import would otherwise leave `pulling` set forever.
                Task.detached {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if p.isRunning { p.terminate() }
                }

                // Stdin carries the JSON, since a large argv fails with E2BIG. A kill ends a blocked write with EPIPE.
                try? input.fileHandleForWriting.write(contentsOf: Data(args.utf8))
                try? input.fileHandleForWriting.close()
            }
            await MainActor.run {
                self.pulling = false
                guard ok else { return self.flash("PHONE PULL FAILED") }
                self.lastPull = Date()

                // Every sent id is in capture_seen now, so a failed delete costs only a resend that imports nothing.
                for id in ids {
                    if let r = self.reminders.calendarItem(withIdentifier: id) as? EKReminder {
                        try? self.reminders.remove(r, commit: false)
                    }
                }
                try? self.reminders.commit()
            }
        }
    }

    private var midnight: Timer?

    private func scheduleMidnight() {
        midnight?.invalidate()
        guard let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 0, minute: 0, second: 2), matchingPolicy: .nextTime) else { return }
        midnight = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSinceNow, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload(); self?.scheduleMidnight() }
        }
    }

    func flash(_ text: String) {
        status = text
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if status == text { status = nil }
        }
    }

    // MARK: Rows

    func rebuild() {
        var out: [Row] = []
        let shown = Set(todos.map(\.id) + plan.map(\.todo.id))

        // Completed todos stay for a moment, in place, before they leave (3.101).
        var list = todos
        for (id, l) in lingering.sorted(by: { $0.value.index < $1.value.index }) where !shown.contains(id) {
            list.insert(l.todo, at: min(l.index, list.count))
        }

        func isDone(_ t: Todo) -> Bool { t.isDone || lingering[t.id] != nil }
        func add(_ t: Todo, slot: Int? = nil, next: Bool = false, indent: Bool = false, time: String? = nil) {
            out.append(.todo(t, slot: slot, next: next, done: isDone(t), indent: indent, time: time))
            if detailID == t.id { out.append(.detail(t)) }
        }

        switch current {
        case .today:
            let items = plan.sorted { $0.rank < $1.rank }
            let doneCount = items.filter { isDone($0.todo) }.count
            out.append(.head(title: "Today", sub: Dates.todayLabel(), done: doneCount, total: max(6, items.count)))
            out.append(.header(title: "Plan", right: items.isEmpty ? "no plan set" : nil))
            let nextID = items.first { !isDone($0.todo) }?.todo.id
            for item in items { add(item.todo, slot: item.rank, next: item.todo.id == nextID) }
            let open = list.filter { $0.state != "waiting" }, waiting = list.filter { $0.state == "waiting" }
            if !open.isEmpty {
                out.append(.header(title: "Also today", right: "\(open.count)"))
                for t in open { add(t, indent: true) }
            }
            if !waiting.isEmpty {
                out.append(.header(title: "Waiting", right: "\(waiting.count)"))
                for t in waiting { add(t, indent: true) }
            }
        case .notes:
            out.append(.noteHead(count: notes.count, archived: showArchived))
            if detailID == Self.draftID {
                out.append(.noteDetail(Note(id: Self.draftID, title: "", body: "", tags: [], pinned: false, archived: false, createdAt: 0, modifiedAt: 0)))
            }
            for n in notes {
                out.append(.note(n))
                if detailID == n.id { out.append(.noteDetail(n)) }
            }
            if notes.isEmpty && detailID != Self.draftID {
                out.append(.message(showArchived ? "No archived notes" : "No notes", showArchived ? nil : "Ideas and scraps that aren't todos go here."))
            }
        case .scheduled, .waiting:
            out.append(.head(title: current.title, sub: "\(list.count)", done: 0, total: 0))
            var last: String?
            for t in list {
                let d = t.date ?? ""
                if d != last { out.append(.header(title: d.isEmpty ? "No date" : Dates.heading(d), right: nil)); last = d }
                add(t)
            }
        case .logbook:
            out.append(.head(title: "Logbook", sub: "\(list.count)", done: 0, total: 0))
            var last: String?
            for t in list {
                let when = t.completedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                let day = when.map { Dates.iso.string(from: $0) } ?? ""
                if day != last { out.append(.header(title: day.isEmpty ? "Earlier" : Dates.heading(day), right: nil)); last = day }
                add(t, time: when.map(Dates.clock.string))
            }
        case .untagged, .tag:
            // Undecided todos first, then scheduled ones by date, then repeats, then waiting ones. The
            // core sends them undated first, then by date, so filtering keeps each group in order.
            out.append(.head(title: current.title, sub: "\(list.count)", done: 0, total: 0))
            for t in list where t.date == nil && t.series == nil && t.state != "waiting" { add(t) }
            for (title, kind) in [("Scheduled", 0), ("Repeating", 1), ("Waiting", 2)] {
                let group = list.filter { t in
                    if t.state == "waiting" { return kind == 2 }
                    return kind == 1 ? t.series != nil : kind == 0 && t.date != nil && t.series == nil
                }
                guard !group.isEmpty else { continue }
                out.append(.header(title: title, right: nil))
                for t in group { add(t, time: t.date.map(Dates.short)) }
            }
        default:
            out.append(.head(title: current.title, sub: "\(list.count)", done: 0, total: 0))
            for t in list { add(t) }
        }

        if current != .today && current != .notes && list.isEmpty {
            out.append(.message("Nothing here", current == .inbox ? "New captures land here." : nil))
        }

        // A card whose todo or note has left the list closes, so it can't pop open when it returns.
        if let d = detailID, d != Self.draftID, !out.contains(where: { $0.selectableID == d }) { detailID = nil }
        rows = out
    }

    // MARK: Actions

    private func send(_ cmd: String, _ args: [String: Any]) {
        Task {
            do {
                try await bus.write(cmd, args)
            } catch {
                flash(error.localizedDescription)
            }
        }
    }

    func toNote() {
        let ids = selectedTodos.map(\.id)
        guard !ids.isEmpty else { return }
        send("todo.to_note", ["ids": ids])
    }

    /// ⌘K. Completes open todos, or reopens a selection that is all done or deleted.
    func complete() {
        let sel = selectedTodos
        guard !sel.isEmpty else { return }

        // The card closes on its todo, wherever focus was. A plan item stays in the list once done,
        // so an open card would hide that anything happened.
        if let d = detailID, sel.contains(where: { $0.id == d }) { detailID = nil }
        let open = sel.filter { $0.state == "open" || $0.state == "waiting" }
        if open.isEmpty {
            rebuild()
            send("todo.reopen", ["ids": sel.map(\.id)])
            return
        }
        for t in open { lingering[t.id] = (t, todos.firstIndex { $0.id == t.id } ?? 0) }
        rebuild()
        send("todo.complete", ["ids": open.map(\.id)])
        let ids = open.map(\.id)
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            for id in ids { lingering[id] = nil }
            rebuild()
        }
    }

    /// ⌘⇧K. Marks the selection waiting, or opens it again when all of it is waiting (3.153).
    func toggleWaiting() {
        let sel = selectedTodos.filter { $0.state == "open" || $0.state == "waiting" }
        guard !sel.isEmpty else { return }
        send("todo.wait", ["ids": sel.map(\.id), "on": !sel.allSatisfy { $0.state == "waiting" }])
    }

    /// `nil` clears the date. Phrases go to the core's parser.
    func setDate(_ phrase: String?) {
        let ids = selectedTodos.map(\.id)
        guard !ids.isEmpty else { return }
        send("todo.date", ["ids": ids, "date": phrase ?? NSNull()])
    }

    func delete() {
        if current == .notes {
            if !selection.isEmpty { send("note.delete", ["ids": selection]) }
            return
        }
        let ids = selectedTodos.filter { $0.state != "deleted" }.map(\.id)
        guard !ids.isEmpty else { return }
        send("todo.delete", ["ids": ids])
    }

    /// Returns true when `letter` belongs to a tag and a todo is selected.
    func toggleTag(letter: String) -> Bool {
        guard let tag = tags.first(where: { $0.letter?.lowercased() == letter }) else { return false }
        let ids = selectedTodos.map(\.id)
        guard !ids.isEmpty else { return false }
        send("todo.tag", ["ids": ids, "toggle": [tag.name]])
        return true
    }

    /// ⌘N. In Notes it opens a blank note card, elsewhere quick entry.
    func newItem() {
        guard current == .notes else { onNewTodo(); return }
        showArchived = false
        detailID = Self.draftID
        selection = []
        reload()
    }

    func toggleArchived() {
        showArchived.toggle()
        detailID = nil
        selection = []
        reload()
    }

    /// ⌘Z undoes the last batch, which may be hours old, so the flash names it.
    func undo() {
        struct Undone: Decodable { let summary: String }
        Task {
            do {
                let u = try await bus.write("undo", [:], as: Undone.self)
                let what = u.summary.split(separator: ":", maxSplits: 1).last ?? Substring(u.summary)
                flash("Undid " + what.trimmingCharacters(in: .whitespaces))
            } catch {
                flash(error.localizedDescription)
            }
        }
    }

    func openDetail() {
        guard selection.count == 1, let id = selection.first else { return }
        detailID = detailID == id ? nil : id
        rebuild()
    }

    /// Keeps text a closed card failed to save and reopens that card, unless another one is open.
    func keepUnsaved(_ id: String, title: String? = nil, body: String? = nil) {
        let kept = unsaved[id]
        unsaved[id] = (title ?? kept?.title, body ?? kept?.body)
        let shown = id == Self.draftID ? current == .notes : rowIDs.contains(id)
        guard detailID == nil, shown else { return }
        selection = id == Self.draftID ? [] : [id]
        detailID = id
        rebuild()
    }

    func takeUnsaved(_ id: String) -> (title: String?, body: String?)? { unsaved.removeValue(forKey: id) }

    func closeDetail() -> Bool {
        guard detailID != nil else { return false }
        detailID = nil
        rebuild()
        return true
    }

    /// ⌥↑ and ⌥↓ move the selected plan step one slot.
    func movePlan(by delta: Int) {
        guard current == .today, selection.count == 1, let id = selection.first else { return }
        var ids = planIDs
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + delta) else { return }
        ids.swapAt(i, i + delta)
        setPlanOrder(ids)
    }

    func setPlanOrder(_ ids: [String]) {
        let byID = Dictionary(plan.map { ($0.todo.id, $0.todo) }, uniquingKeysWith: { a, _ in a })
        plan = ids.enumerated().compactMap { i, id in byID[id].map { PlanItem(rank: i + 1, todo: $0) } }
        rebuild()
        Task {
            do {
                let cur = try await bus.call("plan.show", [:], as: Plan.self)

                // Focus hides some plan items. They keep their slots, and the shown ones fill theirs in the new order.
                let shown = Set(ids)
                var rest = ids[...]
                let full = cur.items.sorted { $0.rank < $1.rank }.map(\.todo.id)
                    .map { shown.contains($0) ? rest.popFirst() ?? $0 : $0 } + rest
                try await bus.write("plan.set", ["date": cur.date, "ids": full])
            } catch {
                flash(error.localizedDescription)
                reload()
            }
        }
    }

    /// ⌘S menu, shown at `point` in `view`.
    func showReschedule(at point: NSPoint, in view: NSView) {
        popMenu.show([
            ("Tomorrow", { self.setDate("tomorrow") }),
            ("Next week", { self.setDate("next week") }),
            ("Next month", { self.setDate("next month") }),
            ("Pick date…", { self.pickDate() }),
            nil,
            ("Clear date", { self.setDate(nil) }),
        ], at: point, in: view)
    }

    func showFocusMenu() {
        var items: [(String, () -> Void)?] = tags.map { t in (t.name, { self.setFocus(t.name) }) }
        if items.isEmpty { items = [("No tags", {})] }
        if focus != nil { items += [nil, ("Focus off", { self.setFocus(nil) })] }
        popMenu.show(items)
    }

    private func pickDate() {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let current = selectedTodos.first?.date.flatMap { Dates.iso.date(from: $0) }
        if let day = pickDay(current ?? tomorrow) { setDate(Dates.iso.string(from: day)) }
    }
}
