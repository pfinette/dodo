import AppKit
import SwiftUI

// What the main window shows, and every action on it. Reads and writes go through Bus.

enum ViewKind: Hashable {
    case inbox, today, scheduled, anytime, waiting, untagged, notes, logbook, trash, projects
    case tag(String)

    /// The views with a ⌘-number. GYSHIDO has ⌘J.
    static let builtins: [ViewKind] = [.inbox, .today, .anytime, .waiting, .scheduled, .notes, .untagged, .logbook, .trash]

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
        case .projects: return "projects"
        }
    }

    var title: String {
        if case .tag(let t) = self { return t }
        return self == .projects ? "GYSHIDO" : name.capitalized
    }
}

/// One line of the list.
enum Row: Hashable {
    case head(String, right: String?)
    case header(String)
    case gap
    case todo(Todo, slot: Int?, next: Bool, done: Bool, time: String?)
    case note(Note)
    case noteHead(archived: Bool)
    case noteDetail(Note)
    case message(String, String?)
    case strip(Agenda)
    case detail(Todo)

    /// The id a selection tracks. Nil for rows that can't be selected.
    var selectableID: String? {
        switch self {
        case .todo(let t, _, _, _, _): return t.id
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

    private static let pinned = ProcessInfo.processInfo.environment["DODO_TODAY"]
    static var today: String { pinned ?? iso.string(from: Date()) }

    /// Minutes since midnight.
    static var minute: Int {
        // Dev aid: DODO_NOW=HH:MM pins the clock, for screenshots.
        if let t = ProcessInfo.processInfo.environment["DODO_NOW"]?.split(separator: ":").compactMap({ Int($0) }), t.count == 2 {
            return t[0] * 60 + t[1]
        }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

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
        case 0: return "Today, \(base)"
        case 1: return "Tomorrow, \(base)"
        default: return base
        }
    }

    /// "today", "tomorrow" or "Wed 25 Nov", for a row's right-hand column.
    static func short(_ s: String) -> String {
        let parts = heading(s).components(separatedBy: ", ")
        return parts.count > 1 ? parts[0].lowercased() : s.isEmpty ? s : day(s)
    }

    private static func shift(_ s: String, _ days: Int) -> String {
        iso.date(from: s).flatMap { Calendar.current.date(byAdding: .day, value: days, to: $0) }.map(iso.string) ?? s
    }

    /// The seven days from Monday of the week `s` is in, moved by `plus` weeks.
    static func week(of s: String, plus: Int) -> [String] {
        let sunday = iso.date(from: s).map { Calendar.current.component(.weekday, from: $0) } ?? 2
        let monday = plus * 7 - (sunday + 5) % 7
        return (0..<7).map { shift(s, monday + $0) }
    }

    /// "23 to 29 November" or "30 November to 6 December", with the year when it isn't this year.
    static func span(_ from: String, _ to: String) -> String {
        let a = full(from).split(separator: " "), b = full(to).split(separator: " ")
        guard a.count == 3, b.count == 3 else { return "\(from) to \(to)" }
        let year = to.prefix(4) == today.prefix(4) ? "" : " \(to.prefix(4))"
        return "\(a[1])\(a[2] == b[2] ? "" : " \(a[2])") to \(b[1]) \(b[2])\(year)"
    }

    /// "Mon 23", for a column of the week.
    static func column(_ s: String) -> String { iso.date(from: s).map { String(human.string(from: $0).dropLast(4)) } ?? s }

    /// "Tuesday 24 November", for the line above the day.
    static func full(_ s: String) -> String {
        guard let d = iso.date(from: s) else { return s }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    // Hooks for the windows other code owns. Defaults do nothing.
    var onNewTodo: () -> Void = {}
    var onSearch: () -> Void = {}
    var onWeek: () -> Void = {}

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

    /// True while the ntfy stream is connected, so captures arrive as they're sent.
    @Published private(set) var phoneLive = false
    private var phoneStream: PhoneStream?

    /// Whole minutes since the last phone pull, or nil before the first.
    var minutesSincePull: Int? { lastPull.map { Int(Date().timeIntervalSince($0) / 60) } }
    @Published private(set) var status: String?

    private var todos: [Todo] = []
    private var plan: [PlanItem] = []
    private var notes: [Note] = []
    @Published private(set) var projects: [Project] = []
    /// The project under the pointer, for the line under the page.
    @Published var pointed: Project?
    private var agenda: Agenda?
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
            MainActor.assumeIsolated { self?.reload(); self?.pull(); self?.refreshAgenda(); self?.greet() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Timers stand still while the Mac sleeps, so the day may have changed without the midnight reload.
            MainActor.assumeIsolated { self?.reload(); self?.pull(); self?.refreshAgenda(); self?.phoneStream?.restart(); self?.scheduleMidnight() }
        }

        scheduleMidnight()
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pull(); self?.refreshAgenda() }
        }
        reload()
        pull()
        refreshAgenda()
        startPhoneStream()
    }

    // MARK: Derived

    var letters: [String: String] {
        Dictionary(uniqueKeysWithValues: tags.compactMap { t in t.letter.flatMap { $0.isEmpty ? nil : (t.name, $0) } })
    }

    var pinnedTags: [Tag] {
        tags.filter { $0.pinned }.sorted { $0.sort < $1.sort }
    }

    /// True when `kind` is one of the two piles to empty and holds something.
    func needsSorting(_ kind: ViewKind) -> Bool {
        switch kind {
        case .inbox: return (counts?.inbox ?? 0) > 0
        case .untagged: return (counts?.untagged ?? 0) > 0
        default: return false
        }
    }

    /// What the number keys do to the selected todo, for the line under Today.
    var rankHint: String? {
        guard current == .today, detailID == nil, selection.count == 1, let t = selectedTodos.first, t.state == "open", lingering[t.id] == nil else { return nil }
        return plan.contains { $0.todo.id == t.id } ? "1 to 6 moves it, 0 takes it off" : "1 to 6 ranks it"
    }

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
            var newProjects = projects
            if kind == .projects {
                newProjects = try await bus.call("project.list", as: [Project].self)
            } else if kind == .notes {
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
            projects = newProjects
            rebuild()
        } catch {
            flash(error.localizedDescription)
        }
    }

    /// Reads today's meetings. Without a sign-in or a network there is no strip, rather than an old one.
    private func refreshAgenda() {
        Task {
            let new = try? await bus.call("agenda", as: Agenda.self)
            guard new != agenda else { return }
            agenda = new
            rebuild()
        }
    }

    /// The first time the app comes forward each day, it shows the projects before anything else (SPEC 3.183).
    private func greet() {
        let seen = UserDefaults.standard
        guard detailID == nil, seen.string(forKey: "projectsShown") != Dates.today else { return }
        seen.set(Dates.today, forKey: "projectsShown")
        Task {
            if let list = try? await bus.call("project.list", as: [Project].self), !list.isEmpty { current = .projects }
        }
    }

    func setFocus(_ tag: String?) {
        guard focus != tag else { return }
        focus = tag
        reload()
    }

    private var pulling = false

    /// Connects to the ntfy topic in `PhoneStream.configFile`, if there is one.
    private func startPhoneStream() {

        // A dev run's scratch database must never take the real captures.
        guard ProcessInfo.processInfo.environment["DODO_DB"] == nil else { return }
        phoneStream = PhoneStream(
            importer: { [weak self] args in await self?.runImport(args) ?? false },
            onLive: { [weak self] live in
                self?.phoneLive = live
                if live { self?.lastPull = Date() }
            })
        phoneStream?.restart()
    }

    /// The iCloud Drive folder the phone's Shortcut saves captures to when it's offline, one text file each.
    nonisolated static let captureFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Dodo")

    /// Imports the text files in the capture folder, then deletes them. Switching back to the app
    /// pulls at most once a minute. Imports reach the views through serve's change event.
    private func pull() {

        // A dev run's scratch database must never drain the real folder.
        guard ProcessInfo.processInfo.environment["DODO_DB"] == nil else { return }
        guard !pulling, lastPull.map({ Date().timeIntervalSince($0) >= 60 }) ?? true else { return }
        pulling = true
        Task.detached {
            let (files, args) = Store.readCaptures(in: Store.captureFolder)
            await MainActor.run { self.importFiles(files, args) }
        }
    }

    /// The capture files in `folder` and their `capture.import` args. Reading a file iCloud hasn't
    /// downloaded yet waits for it, so this runs off the main actor. A missing folder reads as empty.
    nonisolated static func readCaptures(in folder: URL) -> ([URL], String) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        var files: [URL] = []
        var items: [[String: Any]] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let ms = Int64((v.creationDate ?? Date()).timeIntervalSince1970 * 1000)

            // A `dodo-` file is the Shortcut's backup and shares its id with the ntfy message.
            // Other names may repeat once their file is gone, so their id adds the creation time.
            let stem = stem(url.lastPathComponent)
            let id = stem.hasPrefix("dodo-") ? stem : "\(url.lastPathComponent)@\(ms)"
            items.append(["id": id, "text": text.trimmingCharacters(in: .whitespacesAndNewlines), "created_at": ms])
            files.append(url)
        }
        let args = String(decoding: (try? JSONSerialization.data(withJSONObject: ["items": items])) ?? Data(), as: UTF8.self)
        return (files, args)
    }

    /// `name` without a `.txt` extension.
    nonisolated static func stem(_ name: String) -> String {
        name.lowercased().hasSuffix(".txt") ? String(name.dropLast(4)) : name
    }

    private func importFiles(_ files: [URL], _ args: String) {
        guard !files.isEmpty else {
            pulling = false
            lastPull = Date()
            return
        }
        Task {
            let ok = await runImport(args)
            pulling = false
            guard ok else { return }
            lastPull = Date()

            // Every sent id is in capture_seen now, so a failed delete costs only a resend that imports nothing.
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Runs `dodo raw capture.import` as its own process, so a slow page-title fetch never stalls `serve`.
    /// Flashes on failure.
    func runImport(_ args: String) async -> Bool {
        let bin = Bus.binary()
        let ok = await Task.detached {
            let p = Process()
            p.executableURL = bin
            p.arguments = ["raw", "capture.import", "-"]
            let input = Pipe()
            p.standardInput = input
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                p.terminationHandler = { cont.resume(returning: $0.terminationStatus == 0) }
                do { try p.run() } catch {
                    p.terminationHandler = nil
                    cont.resume(returning: false)
                    return
                }

                // A hung import would otherwise block every later one.
                Task.detached {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if p.isRunning { p.terminate() }
                }

                // Stdin carries the JSON, since a large argv fails with E2BIG. A kill ends a blocked write with EPIPE.
                try? input.fileHandleForWriting.write(contentsOf: Data(args.utf8))
                try? input.fileHandleForWriting.close()
            }
        }.value
        if !ok { flash("Couldn't add the phone's captures") }
        return ok
    }

    private var midnight: Timer?

    private func scheduleMidnight() {
        midnight?.invalidate()
        guard let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 0, minute: 0, second: 2), matchingPolicy: .nextTime) else { return }
        midnight = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSinceNow, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload(); self?.refreshAgenda(); self?.scheduleMidnight() }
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
        let head = Row.head(current.title, right: list.isEmpty ? nil : "\(list.count)")
        func add(_ t: Todo, slot: Int? = nil, next: Bool = false, time: String? = nil) {
            out.append(.todo(t, slot: slot, next: next, done: isDone(t), time: time))
            if detailID == t.id { out.append(.detail(t)) }
        }

        switch current {
        case .today:
            let day = agenda.flatMap { $0.date == Dates.today ? $0 : nil }
            out.append(.head(Dates.full(Dates.today), right: nil))
            if let day { out.append(.strip(day)) }
            let nextID = plan.first { !isDone($0.todo) }?.todo.id
            for item in plan { add(item.todo, slot: item.rank, next: item.todo.id == nextID) }
            if nextID == nil {
                let rankable = list.contains { $0.state == "open" && !isDone($0) }
                out.append(rankable ? .message(plan.isEmpty ? "What matters today?" : "What comes next?", "Press 1 to 6 on a todo")
                    : .message(plan.isEmpty && list.isEmpty ? "Nothing for today" : "All done", nil))
            }
            if !list.isEmpty { out.append(.gap) }
            for t in list where t.state != "waiting" { add(t) }
            for t in list where t.state == "waiting" { add(t) }
        case .projects: break
        case .notes:
            out.append(.noteHead(archived: showArchived))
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
        case .scheduled:
            out.append(head)
            var last: String?
            for t in list {
                let d = t.date ?? ""
                if d != last { out.append(.header(d.isEmpty ? "No date" : Dates.heading(d))); last = d }
                add(t)
            }
        case .logbook:
            out.append(head)
            var last: String?
            for t in list {
                let when = t.completedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                let day = when.map { Dates.iso.string(from: $0) } ?? ""
                if day != last { out.append(.header(day.isEmpty ? "Earlier" : Dates.heading(day))); last = day }
                add(t, time: when.map(Dates.clock.string))
            }
        case .untagged, .tag:
            // Undecided todos first, then scheduled ones by date, then repeats, then waiting ones. The
            // core sends them undated first, then by date, so filtering keeps each group in order.
            out.append(head)
            for t in list where t.date == nil && t.series == nil && t.state != "waiting" { add(t) }
            for (title, kind) in [("Scheduled", 0), ("Repeating", 1), ("Waiting", 2)] {
                let group = list.filter { t in
                    if t.state == "waiting" { return kind == 2 }
                    return kind == 1 ? t.series != nil : kind == 0 && t.date != nil && t.series == nil
                }
                guard !group.isEmpty else { continue }
                out.append(.header(title))
                for t in group { add(t, time: t.date.map(Dates.short)) }
            }
        default:
            out.append(head)
            for t in list { add(t) }
        }

        if ![.today, .notes, .projects].contains(current) && list.isEmpty {
            out.append(.message("Nothing here", current == .inbox ? "New captures land here." : nil))
        }

        // A card whose todo, note or project is gone closes, so it can't pop open when it returns.
        if let d = detailID, d != Self.draftID, !out.contains(where: { $0.selectableID == d }), !projects.contains(where: { $0.id == d }) { detailID = nil }
        rows = out
    }

    // MARK: Actions

    func send(_ cmd: String, _ args: [String: Any]) {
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

        // The card closes on its todo, wherever focus was. A ranked todo stays in the list once done,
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

    /// Puts a project at `index`. False when it isn't one or is already there.
    func moveProject(_ id: String?, to index: Int) -> Bool {
        guard let at = projects.firstIndex(where: { $0.id == id }), at != index else { return false }
        send("project.move", ["id": projects[at].id, "to": index])
        return true
    }

    /// ⌘N. In Notes and GYSHIDO it opens a blank card, elsewhere quick entry.
    func newItem() {
        guard current == .notes || current == .projects else { onNewTodo(); return }
        showArchived = false
        detailID = Self.draftID
        selection = []
        reload()
    }

    /// A jump to a note shows the list it sits in, archived or not.
    func setShowArchived(_ on: Bool) { showArchived = on }

    func toggleArchived() {
        showArchived.toggle()
        detailID = nil
        selection = []
        reload()
    }

    /// ⌘Z undoes the last batch, which may be hours old, so the flash names it.
    func undo() {
        Task {
            do {
                let u = try await bus.write("undo", [:], as: Undone.self)
                // A todo checked off a moment ago stops drawing as done at once.
                lingering.removeAll()
                rebuild()
                flash(u.label)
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

    /// 1 to 6 give the selected todos that rank for today. 0, or the number a todo has already, takes it off.
    func rank(_ n: Int) {
        let sel = selectedTodos
        guard !sel.isEmpty else { return }
        let off = n == 0 || sel.count == 1 && plan.contains { $0.todo.id == sel[0].id && $0.rank == n }

        // A todo ranked out of the tray moves up, and the next one takes its place under the cursor.
        if !off, current == .today, sel.count == 1 {
            let tray = todos.filter { $0.state == "open" && lingering[$0.id] == nil }.map(\.id)
            if let i = tray.firstIndex(of: sel[0].id) { selection = [tray[i + 1 < tray.count ? i + 1 : max(i - 1, 0)]] }
        }
        setRank(sel.map(\.id), off ? nil : n)
    }

    func setRank(_ ids: [String], _ n: Int?) { send("todo.rank", ["ids": ids, "rank": n ?? NSNull()]) }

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
        pickDay(current ?? tomorrow) { self.setDate(Dates.iso.string(from: $0)) }
    }
}

/// What the core's `undo` reports. The flash names the change it took back.
struct Undone: Decodable {
    let summary: String

    var label: String {
        let what = summary.split(separator: ":", maxSplits: 1).last ?? Substring(summary)
        return "Undid " + what.trimmingCharacters(in: .whitespaces)
    }
}
