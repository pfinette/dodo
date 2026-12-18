import Combine
import SwiftUI

// The week in its own window (SPEC 3.17). Meetings and todos by day, with the undated todos on a shelf below.
// Dropping a todo on a day gives it that date, and dropping it on the shelf clears the date.

@MainActor
final class WeekModel: ObservableObject {
    struct Day: Identifiable {
        let date: String
        var steps: [PlanItem] = []
        var todos: [Todo] = []
        var done: [Todo] = []
        var id: String { date }

        func holds(_ id: String) -> Bool { steps.contains { $0.todo.id == id } || todos.contains { $0.id == id } }
    }

    /// Weeks from the current one.
    @Published var offset = 0 { didSet { agendas = [:]; load() } }
    @Published private(set) var days = Dates.week(of: Dates.today, plus: 0).map { Day(date: $0) }
    @Published private(set) var shelf: [Todo] = []
    @Published private(set) var agendas: [String: Agenda] = [:]

    private let bus = Bus.shared

    func load(calendar: Bool = true) {
        let dates = Dates.week(of: Dates.today, plus: offset)
        if days.map(\.date) != dates { days = dates.map { Day(date: $0) } }
        Task {
            do { try await fetch(dates) } catch { Store.shared.flash(error.localizedDescription) }
        }
        guard calendar else { return }
        Task {
            // Without a sign-in or a network there are no meetings, rather than old ones.
            let a = (try? await bus.call("agenda", ["date": dates[0], "days": 7], as: [Agenda].self)) ?? []
            if days.first?.date == dates[0] { agendas = Dictionary(a.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a }) }
        }
    }

    private func fetch(_ dates: [String]) async throws {
        let today = Dates.today
        let filter = Store.shared.focus.map { ["tags": [$0]] } ?? [:]
        func view(_ name: String, _ args: [String: Any] = [:]) async throws -> [Todo] {
            try await bus.call("view", args.merging(filter) { a, _ in a }.merging(["name": name]) { a, _ in a }, as: ViewResult.self).todos
        }
        let dated = try await view("scheduled") + view("waiting")
        let undated = try await view("anytime") + view("inbox")
        // shortcut: earlier weeks show what the last 500 finished todos hold, page the logbook if that runs short.
        let done = try await view("logbook", ["limit": 500])
        var plans: [String: [PlanItem]] = [:]

        // Tomorrow's plan counts in every week, so its steps never show as undated.
        for d in Set(dates + [today, Dates.tomorrow]) where d >= today {
            plans[d] = try await bus.call("plan.show", ["date": d], as: Plan.self).items
                .filter { i in Store.shared.focus.map(i.todo.tags.contains) ?? true }
        }
        guard days.map(\.date) == dates else { return }
        days = dates.map { Self.day($0, today: today, plan: plans[$0] ?? [], dated: dated, done: done) }
        let planned = Set(plans.values.joined().map(\.todo.id))
        shelf = undated.filter { !planned.contains($0.id) }
    }

    /// One day's column. Late todos sit in today, and a past day holds only what was finished on it.
    static func day(_ date: String, today: String, plan: [PlanItem], dated: [Todo], done: [Todo]) -> Day {
        var day = Day(date: date)
        let finished = done.filter { t in
            t.completedAt.map { Dates.iso.string(from: Date(timeIntervalSince1970: Double($0) / 1000)) } == date
        }
        if date <= today {
            let steps = plan.map(\.todo).filter(\.isDone)
            day.done = steps + finished.reversed().filter { t in !steps.contains { $0.id == t.id } }
        }
        guard date >= today else { return day }
        day.steps = plan.filter { !$0.todo.isDone }
        let planned = Set(plan.map(\.todo.id))
        day.todos = dated.filter { t in
            guard let d = t.date, !planned.contains(t.id) else { return false }
            return d == date || date == today && d < today
        }
        return day
    }

    func complete(_ t: Todo) { write("todo.complete", ["ids": [t.id]]) }

    /// Moves a dropped todo to `date`, or to the shelf without one. False when there is nothing to do.
    func drop(_ ids: [String], on date: String?) -> Bool {
        guard let id = ids.first, days.contains(where: { $0.holds(id) }) || shelf.contains(where: { $0.id == id }) else { return false }
        if let date { if days.first(where: { $0.date == date })?.holds(id) ?? false { return false } }
        else if shelf.contains(where: { $0.id == id }) { return false }
        write("todo.date", ["ids": [id], "date": date ?? NSNull(), "unplan": true])
        return true
    }

    private func write(_ cmd: String, _ args: [String: Any]) {
        Task {
            do { try await bus.write(cmd, args) } catch { Store.shared.flash(error.localizedDescription) }
        }
    }
}

struct WeekView: View {
    @StateObject private var model = WeekModel()
    @ObservedObject private var store = Store.shared

    private static let gap: CGFloat = 6
    private let refresh = Timer.publish(every: 300, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 12)
            HStack(spacing: Self.gap) {
                ForEach(model.days.prefix(5)) { column($0) }
                GeometryReader { g in
                    VStack(spacing: Self.gap) {
                        ForEach(model.days.suffix(2)) { column($0, weekend: true).frame(height: max(0, g.size.height - Self.gap) * share($0.date)) }
                    }
                }
            }
            .padding(.top, 20)
            Shelf(model: model).padding(.top, 20)
        }
        .padding(.horizontal, 28)
        .padding(.top, 48)
        .padding(.bottom, 16)
        .frame(minWidth: 960, minHeight: 520)
        .background(Color(Theme.body))
        .ignoresSafeArea()
        .background { Button("") { store.undo() }.keyboardShortcut("z").opacity(0).accessibilityHidden(true) }
        .onAppear { model.offset = 0 }
        .onReceive(NotificationCenter.default.publisher(for: .coreChanged)) { _ in model.load(calendar: false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.load() }
        .onReceive(refresh) { _ in model.load() }
        .onChange(of: store.focus) { model.load(calendar: false) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(Dates.span(model.days[0].date, model.days[6].date)).font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink))
            Group {
                if let s = store.status { Text(s).meta(strong: true) }
                else if let f = store.focus { Text("Focus on \(f)").meta(strong: true) }
            }
            .lineLimit(1).padding(.leading, 12)
            Spacer(minLength: 8)
            KeyButton(title: "Earlier", help: "⌘[") { model.offset -= 1 }.keyboardShortcut("[")
            KeyButton(title: "This week", enabled: model.offset != 0) { model.offset = 0 }
            KeyButton(title: "Later", help: "⌘]") { model.offset += 1 }.keyboardShortcut("]")
        }
        .frame(height: 28)
    }

    private func column(_ d: WeekModel.Day, weekend: Bool = false) -> some View {
        DayColumn(model: model, day: d, agenda: model.agendas[d.date], meetings: weekend ? 0 : meetings, weekend: weekend)
    }

    /// The weekend splits its column evenly, until one of the two is today and takes two thirds.
    private func share(_ date: String) -> CGFloat {
        guard model.days.suffix(2).contains(where: { $0.date == Dates.today }) else { return 1 / 2 }
        return date == Dates.today ? 2 / 3 : 1 / 3
    }

    /// Every weekday gives its meetings the room the busiest one needs, so the todos start on one line.
    private var meetings: Int {
        model.days.prefix(5).compactMap { model.agendas[$0.date].map { Meetings.lines($0.events).count } }.max() ?? 0
    }
}

private struct DayColumn: View {
    @ObservedObject var model: WeekModel
    let day: WeekModel.Day
    let agenda: Agenda?
    let meetings: Int
    let weekend: Bool
    @State private var over = false
    @State private var showsDone = false

    var body: some View {
        let today = day.date == Dates.today, past = day.date < Dates.today
        let field = VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(Dates.column(day.date)).font(.sans(15, .semibold)).foregroundStyle(Color(past ? Theme.soft : Theme.ink))
                Spacer(minLength: 4)
                if let agenda, !past, !weekend { Text(DayStrip.openLabel(agenda)).meta() }
            }
            .lineLimit(1)
            .frame(height: 24)
            if let agenda {
                if !weekend { DayStrip(agenda: agenda, compact: true).padding(.top, 4).padding(.bottom, 14) }
                Meetings(events: agenda.events).frame(minHeight: CGFloat(meetings) * Meetings.line, alignment: .top)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !day.done.isEmpty {
                        TodoLine(marker: .check, title: "\(day.done.count) done", finish: { showsDone.toggle() }, open: { showsDone.toggle() })
                            .help(day.done.map(\.title).joined(separator: "\n"))
                    }
                    if showsDone {
                        ForEach(day.done) { t in TodoLine(marker: .check, title: t.title, open: { PaletteModel.reveal(t, open: true); AppDelegate.openMain() }) }
                    }
                    ForEach(day.steps, id: \.todo.id) { s in
                        line(s.todo, .number(s.rank, now: today && s.rank == day.steps.first?.rank))
                    }
                    if !day.steps.isEmpty, !day.todos.isEmpty { Color.clear.frame(height: 14) }
                    ForEach(day.todos) { line($0, .ring(waiting: $0.state == "waiting")) }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            .padding(.top, agenda.map { !weekend || !Meetings.lines($0.events).isEmpty } ?? false ? 16 : 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(over ? Theme.quiet : today ? Theme.today : Theme.side)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Dates.full(day.date))

        // A todo dropped on a past day would only come back as late.
        if past { field } else {
            field.dropDestination(for: String.self) { ids, _ in model.drop(ids, on: day.date) } isTargeted: { over = $0 }
        }
    }

    private func line(_ t: Todo, _ marker: TodoLine.Marker) -> some View {
        TodoLine(marker: marker, title: t.title, seed: t.id, late: t.fact(done: false, time: nil).flatMap { $0.late ? $0.text : nil },
                 finish: { model.complete(t) }, open: { PaletteModel.reveal(t, open: true); AppDelegate.openMain() })
            .draggable(t.id)
    }
}

/// A day's meetings, quieter than its todos. Routine ones show only on the scale above.
private struct Meetings: View {
    static let line: CGFloat = 20
    let events: [Agenda.Event]

    /// Five lines at most. A busier day names four meetings and counts the rest.
    static func lines(_ events: [Agenda.Event]) -> [Agenda.Event?] {
        let own = events.filter { !$0.routine }
        return own.count > 5 ? own.prefix(4).map { $0 } + [nil] : own
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Self.lines(events).enumerated()), id: \.offset) { _, e in
                if let e {
                    HStack(spacing: 0) {
                        Text(DayStrip.clock(e.start)).meta().frame(width: 42, alignment: .leading)
                        Text(e.title).meta()
                    }
                    .frame(height: Self.line)
                    .contentShape(Rectangle())
                    .onTapGesture { DayStrip.join(e) }
                    .help(e.url == nil ? e.title : "Join the call")
                } else {
                    let rest = events.filter { !$0.routine }.dropFirst(4)
                    Text("\(rest.count) more").meta().frame(height: Self.line)
                        .help(rest.map { "\(DayStrip.clock($0.start)) \($0.title)" }.joined(separator: "\n"))
                }
            }
        }
        .lineLimit(1)
    }
}

/// A todo in a narrow column, on two lines at most.
private struct TodoLine: View {
    enum Marker { case ring(waiting: Bool), number(Int, now: Bool), check }

    let marker: Marker
    let title: String
    var seed = ""
    var late: String?
    var finish: (() -> Void)?
    let open: () -> Void

    var body: some View {
        let now = if case .number(_, true) = marker { true } else { false }
        let done = if case .check = marker { true } else { false }
        HStack(alignment: .top, spacing: 0) {
            Button { finish?() } label: {
                mark.frame(width: 13, height: 18).frame(width: 22, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(finish != nil)
            .accessibilityLabel(done ? "Done" : "Finish \(title)")
            VStack(alignment: .leading, spacing: 0) {

                // The step you are on is set in bold over a highlighter swipe, as in Today.
                Text(title).font(.sans(13, now ? .bold : .regular)).foregroundStyle(Color(done ? Theme.soft : now ? Theme.onMarker : Theme.ink))
                    .textRenderer(Highlighter(seed: seed, ink: now ? Color(Theme.marker) : nil))
                    .lineLimit(2).lineSpacing(2).frame(minHeight: 18)
                if let late { Text(late).meta() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .help(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, open)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var mark: some View {
        switch marker {
        case .ring(let waiting): Ring(waiting: waiting)
        case .number(let n, _): Text("\(n)").font(.sans(13)).foregroundStyle(Color(Theme.soft)).fixedSize()
        case .check: Image(systemName: "checkmark").font(.system(size: 10, weight: .medium)).foregroundStyle(Color(Theme.soft))
        }
    }
}

/// Draws a highlighter swipe behind each line of a text, or nothing without `ink`.
private struct Highlighter: TextRenderer {
    let seed: String
    let ink: Color?

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        if let ink {
            for (i, line) in layout.enumerated() {
                let b = line.typographicBounds.rect
                for (j, shape) in Swipe.shapes(from: b.minX, to: b.maxX, mid: b.midY, half: 9, seed: seed + "\(i)").enumerated() {
                    ctx.fill(Path(shape.cgPath), with: .color(j == 0 ? ink : Color(Theme.pool)))
                }
            }
        }
        for line in layout { ctx.draw(line) }
    }
}

/// The undated todos, two rows of them before it scrolls.
private struct Shelf: View {
    @ObservedObject var model: WeekModel
    @State private var over = false

    private static let cell: CGFloat = 46

    var body: some View {
        let rows = (model.shelf.count + 5) / 6
        VStack(alignment: .leading, spacing: 4) {
            Text("No date").meta().padding(.horizontal, 12)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 0) {
                    ForEach(model.shelf) { t in
                        TodoLine(marker: .ring(waiting: false), title: t.title, finish: { model.complete(t) }, open: { PaletteModel.reveal(t, open: true); AppDelegate.openMain() })
                            .draggable(t.id)
                            .padding(.horizontal, 12)
                            .frame(height: Self.cell, alignment: .top)
                    }
                }
            }
            .scrollIndicators(.never)
            // A third row peeks out, so it's clear there is more.
            .frame(height: rows > 2 ? Self.cell * 2.5 : Self.cell * CGFloat(max(rows, 1)))
        }
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(over ? Theme.quiet : Theme.body)))
        .dropDestination(for: String.self) { ids, _ in model.drop(ids, on: nil) } isTargeted: { over = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Todos without a date")
    }
}
