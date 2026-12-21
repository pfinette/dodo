import SwiftUI

// The project table in its own window (SPEC 3.18). About ten cards, and moving one to Now, Today or This week
// is the decision. The core holds the rules, so a move it refuses comes back as a line at the top.

/// A project's color, and the only place in Dodo where one shows (D68).
enum ProjectInk {
    static let all: [(name: String, hex: UInt32)] = [
        ("vermilion", 0xC2412D), ("cobalt", 0x3F80CC), ("verdigris", 0x3E8C82), ("brass", 0xDDA73A), ("plum", 0x573A70),
        ("orange", 0xEC5B13), ("bottle", 0x234A39), ("navy", 0x24345A), ("roast", 0x5E3B24), ("heather", 0xB9A4D2),
    ]

    /// Muted toward warm grey, 28% in light mode and 38% in dark.
    static func color(_ name: String) -> Color {
        let hex = all.first { $0.name == name }?.hex ?? 0x8A8A84
        return Color(Theme.dyn(mix(hex, 0.72), mix(hex, 0.62)))
    }

    private static func mix(_ hex: UInt32, _ t: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { out, s in
            let ink = Double((hex >> UInt32(s)) & 0xFF), grey = Double((0xE7E5DF >> UInt32(s)) & 0xFF)
            return out | UInt32(ink * t + grey * (1 - t)) << UInt32(s)
        }
    }
}

@MainActor
final class ProjectsModel: ObservableObject {
    @Published private(set) var cards: [Project] = []
    @Published var selection: String?
    @Published var editing: String?
    @Published var adding = false

    var typing: Bool { editing != nil || adding }

    /// The card the window's keys act on. None while an editor is open, since its key presses reach the window too.
    var target: String? { typing ? nil : selection }

    func load() {
        Task {
            do { show(try await Bus.shared.call("project.list", as: [Project].self)) } catch { fail(error) }
        }
    }

    /// A card that went in the box or was deleted is let go, or keys would still act on it unseen.
    func show(_ new: [Project]) {
        cards = new
        let table = Set(new.filter { $0.zone != "box" }.map(\.id))
        if let id = selection, !table.contains(id) { selection = nil }
        if let id = editing, !table.contains(id) { editing = nil }
    }

    func cards(in zone: String) -> [Project] { cards.filter { $0.zone == zone } }

    func send(_ cmd: String, _ id: String, _ args: [String: Any] = [:]) {
        Task {
            do { try await Bus.shared.write("project.\(cmd)", args.merging(["id": id]) { a, _ in a }) } catch { fail(error) }
        }
    }

    /// Takes a dropped card. False for anything else, such as a todo from the week.
    func drop(_ ids: [String], _ to: [String: Any]) -> Bool {
        guard let id = ids.first, cards.contains(where: { $0.id == id }) else { return false }
        selection = id
        send("move", id, to)
        return true
    }

    func fail(_ error: Error) { Store.shared.flash(error.localizedDescription) }
}

struct ProjectsView: View {
    @StateObject private var model = ProjectsModel()
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 20) {
                        Zone(model: model, zone: "now", title: "Now", limit: 1)
                        Zone(model: model, zone: "today", title: "Today", limit: 3)
                    }
                    Zone(model: model, zone: "week", title: "This week", limit: 5)
                    Loose(model: model)
                    Boxed(model: model)
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 28)
        .padding(.top, 48)
        .padding(.bottom, 16)
        .frame(minWidth: 1220, minHeight: 640)
        .background(Color(Theme.body))
        .ignoresSafeArea()
        .background {
            Group {
                Button("") { store.undo() }.keyboardShortcut("z")
                Button("") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .disabled(model.typing).opacity(0).accessibilityHidden(true)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { model.load(); focused = true }
        .onChange(of: model.typing) { focused = !model.typing }
        .onReceive(NotificationCenter.default.publisher(for: .coreChanged)) { _ in model.load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in model.load() }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.subtracting(.numericPad).isEmpty, let id = model.target else { return .ignored }
            switch press.key {
            case .return: model.editing = id
            default:
                guard let zone = ["1": "now", "2": "today", "3": "week", "0": "off"][press.characters] else { return .ignored }
                model.send("move", id, ["zone": zone])
            }
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(Dates.full(Dates.today)).font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink))
            if let s = store.status { Text(s).meta(strong: true).lineLimit(1).padding(.leading, 12) }
            Spacer(minLength: 8)
            KeyButton(title: "New card", help: "⌘N") { model.adding = true }
                .keyboardShortcut("n")
                .popover(isPresented: $model.adding, arrowEdge: .bottom) { ProjectEditor(model: model, card: nil) }
        }
        .frame(height: 28)
        .padding(.horizontal, 12)
    }
}

/// Now, Today or This week. A free spot is a card-shaped dip. Overnight, This week can take in more than its
/// five, and those wrap onto a second row.
private struct Zone: View {
    @ObservedObject var model: ProjectsModel
    let zone: String
    let title: String
    let limit: Int
    @State private var over = false

    var body: some View {
        let here = model.cards(in: zone), big = zone == "now", width = CardFace.width(big), spots = CGFloat(limit)
        VStack(alignment: .leading, spacing: 10) {
            Text(title).meta()
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 12), count: limit), alignment: .leading, spacing: 12) {
                ForEach(here) { CardView(model: model, card: $0) }
                ForEach(0..<max(0, limit - here.count), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 8).fill(Color(Theme.slot)).frame(width: width, height: CardFace.height(big))
                }
            }
            .frame(width: spots * width + (spots - 1) * 12)
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
        .frame(maxWidth: big ? nil : .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(over ? Theme.quiet : Theme.side)))
        .dropDestination(for: String.self) { ids, _ in model.drop(ids, ["zone": zone]) } isTargeted: { over = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// The cards not in play, lying a little askew.
private struct Loose: View {
    @ObservedObject var model: ProjectsModel
    @State private var over = false
    private static let tilt: [(Double, CGFloat)] = [(-1.4, 0), (0.9, 4), (-0.5, -2), (1.6, 2)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Not this week").meta()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: CardFace.width(false), maximum: CardFace.width(false)), spacing: 20, alignment: .leading)],
                      alignment: .leading, spacing: 18) {
                ForEach(Array(model.cards(in: "off").enumerated()), id: \.element.id) { i, card in
                    let t = Self.tilt[i % 4]
                    CardView(model: model, card: card).rotationEffect(.degrees(t.0)).offset(y: t.1)
                }
            }
        }
        .padding(EdgeInsets(top: 4, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(over ? Theme.quiet : Theme.body)))
        .dropDestination(for: String.self) { ids, _ in model.drop(ids, ["zone": "off"]) } isTargeted: { over = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Not this week")
    }
}

/// Finished and killed cards, folded into one line.
private struct Boxed: View {
    @ObservedObject var model: ProjectsModel
    @State private var open = false

    var body: some View {
        let cards = model.cards(in: "box").sorted { ($0.ended ?? "") > ($1.ended ?? "") }
        let done = cards.count { $0.finished == true }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button { open.toggle() } label: { Text("Box: \(done) finished, \(cards.count - done) killed").meta().contentShape(Rectangle()) }
                    .buttonStyle(.plain).focusable(false)
                if open {
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        ForEach(cards) { c in
                            GridRow {
                                Text(c.name).font(.sans(13)).foregroundStyle(Color(Theme.ink))
                                Text("\(c.finished == true ? "Finished" : "Killed") \(Dates.short(c.ended ?? ""))").meta()
                                Text(c.epitaph).meta()
                                KeyButton(title: "Put back") { model.send("move", c.id, ["zone": "off"]) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// A card you can select, open, drag, and drop another card onto to swap the two.
private struct CardView: View {
    @ObservedObject var model: ProjectsModel
    let card: Project

    var body: some View {
        CardFace(model: model, card: card)
            .overlay {
                if model.selection == card.id {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Color(Theme.ink), lineWidth: 2).padding(-4)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { model.selection = card.id; model.editing = card.id }
            .simultaneousGesture(TapGesture().onEnded { model.selection = card.id })
            .draggable(card.id) { CardFace(model: model, card: card) }
            .dropDestination(for: String.self) { ids, _ in model.drop(ids, ["onto": card.id]) }
            .popover(isPresented: Binding(get: { model.editing == card.id }, set: { if !$0, model.editing == card.id { model.editing = nil } }),
                     arrowEdge: .trailing) { ProjectEditor(model: model, card: card) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(model.selection == card.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.selection = card.id }
            .accessibilityAction(named: "Edit") { model.editing = card.id }
    }
}

/// Off the table a card fades after 14 days out of play, and after 30 it asks Keep or Kill.
private struct CardFace: View {
    let model: ProjectsModel
    let card: Project

    static func width(_ big: Bool) -> CGFloat { big ? 300 : 208 }
    static func height(_ big: Bool) -> CGFloat { big ? 184 : 128 }

    var body: some View {
        let big = card.zone == "now"
        let dusty = card.zone == "off" && card.idleDays >= 14
        let stale = card.zone == "off" && card.idleDays >= 30
        let color = ProjectInk.color(card.color)
        VStack(alignment: .leading, spacing: big ? 8 : 4) {
            HStack(spacing: 6) {
                if !big { InkMark(color: color, seed: card.id).opacity(stale ? 0.35 : dusty ? 0.55 : 1) }
                Text(card.name).font(.sans(big ? 26 : 15, big ? .semibold : .regular))
                    .foregroundStyle(Color(stale ? Theme.mark : dusty ? Theme.soft : Theme.ink))
                    .lineLimit(1)
            }
            Text(card.outcome).font(.sans(big ? 15 : 13)).foregroundStyle(Color(dusty ? Theme.mark : Theme.soft))
                .lineLimit(stale ? 1 : big ? 3 : 2)
                .lineSpacing(2)
            Spacer(minLength: 0)
            if stale {
                HStack(spacing: 6) {
                    KeyButton(title: "Keep") { model.send("keep", card.id) }
                    KeyButton(title: "Kill") { model.send("end", card.id, ["finished": false]) }
                }
            }
            HStack {
                Text(card.fact).meta(late: stale)
                Spacer(minLength: 8)
                DayDots(played: card.played, color: color, big: big).opacity(dusty ? 0.5 : 1)
            }
        }
        .padding(EdgeInsets(top: big ? 20 : 13, leading: big ? 28 : 14, bottom: big ? 16 : 12, trailing: big ? 20 : 14))
        .frame(width: Self.width(big), height: Self.height(big), alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8)
            ZStack(alignment: .leading) {
                shape.fill(Color(Theme.key).opacity(stale ? 0 : dusty ? 0.45 : 1))
                if big { color.frame(width: 6) }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(Theme.edge)))
            .shadow(color: .black.opacity(dusty ? 0 : big ? 0.12 : 0.06), radius: big ? 10 : 4, y: big ? 5 : 2)
        }
    }
}

/// A square dab of the project's highlighter. `Swipe` smooths its outline, which rounds a stroke this short
/// into a pebble, so the dab has corners of its own. The ink pools on the right, where the pen lifts.
private struct InkMark: View {
    let color: Color
    let seed: String

    var body: some View {
        Canvas { ctx, _ in
            var r = Wobble(seed)
            let dab = Self.stroke(CGRect(x: 2.5, y: 2, width: 13, height: 13), &r)
            let pool = Self.stroke(CGRect(x: 12, y: 0, width: 6, height: 17), &r)
            ctx.fill(dab, with: .color(color.opacity(0.75)))
            ctx.clip(to: dab)
            ctx.fill(pool, with: .color(color.opacity(0.45)))
        }
        .frame(width: 18, height: 17)
        .accessibilityHidden(true)
    }

    /// Four jittered corners, leaning like a chisel tip, with edges that bow a little.
    private static func stroke(_ b: CGRect, _ r: inout Wobble) -> Path {
        let corners = [(b.minX + 0.9, b.minY), (b.maxX + 0.9, b.minY), (b.maxX - 0.9, b.maxY), (b.minX - 0.9, b.maxY)]
            .map { CGPoint(x: $0.0 + r.in(-0.7, 0.7), y: $0.1 + r.in(-0.7, 0.7)) }
        var path = Path()
        path.move(to: corners[0])
        for i in 0..<4 {
            let a = corners[i], c = corners[(i + 1) % 4]
            path.addQuadCurve(to: c, control: CGPoint(x: (a.x + c.x) / 2 + r.in(-0.5, 0.5), y: (a.y + c.y) / 2 + r.in(-0.8, 0.8)))
        }
        path.closeSubpath()
        return path
    }
}

/// Monday to Sunday, filled on days the card was in play. Days still ahead are hollow.
private struct DayDots: View {
    let played: [String]
    let color: Color
    let big: Bool

    var body: some View {
        let week = Dates.week(of: Dates.today, plus: 0)
        HStack(spacing: big ? 4 : 3) {
            ForEach(week, id: \.self) { d in
                let on = played.contains(d), ahead = d > Dates.today
                Circle().fill(on ? color : ahead ? .clear : Color(Theme.edge))
                    .overlay { if ahead { Circle().strokeBorder(Color(Theme.edge)) } }
                    .frame(width: big ? 7 : 5, height: big ? 7 : 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("In play \(week.count(where: played.contains)) days this week")
    }
}

/// Name, outcome, color and the ways out. It saves when a field loses the caret and when it closes, since
/// every save is an undo step. A new card that never got a name is never made.
private struct ProjectEditor: View {
    private struct Draft: Equatable { var name = "", outcome = "", color = "" }

    @ObservedObject var model: ProjectsModel
    @Environment(\.dismiss) private var dismiss
    @State private var id: String?
    @State private var draft: Draft
    @State private var saved: Draft
    @State private var leaving: Way?
    @State private var epitaph = ""
    @FocusState private var focus: Field?

    private enum Field { case name, outcome }
    private enum Way: String { case finish = "Finish", kill = "Kill", delete = "Delete" }

    init(model: ProjectsModel, card: Project?) {
        self.model = model
        let taken = model.cards.filter { $0.zone != "box" }.map(\.color)
        let start = card.map { Draft(name: $0.name, outcome: $0.outcome, color: $0.color) }
            ?? Draft(color: (ProjectInk.all.first { !taken.contains($0.name) } ?? ProjectInk.all[0]).name)
        _id = State(initialValue: card?.id)
        _draft = State(initialValue: start)
        _saved = State(initialValue: start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PlainField(hint: "Name", text: $draft.name).font(.sans(17, .semibold)).focused($focus, equals: .name)
            PlainField(hint: "One line on the outcome", text: $draft.outcome).font(.sans(13)).focused($focus, equals: .outcome)
            HStack(spacing: 6) {
                ForEach(ProjectInk.all, id: \.name) { c in
                    let on = draft.color == c.name
                    Button { draft.color = c.name; save() } label: {
                        InkMark(color: ProjectInk.color(c.name), seed: c.name)
                            .padding(3)
                            .overlay { if on { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(Theme.ink), lineWidth: 1.5) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let id { ways(id) }
        }
        .foregroundStyle(Color(Theme.ink))
        .padding(18)
        .frame(width: 344)
        .presentationBackground(Color(Theme.body))
        .onAppear { if id == nil { focus = .name } }
        .onSubmit { if leaving == nil { dismiss() } }
        .onChange(of: focus) { save() }
        .onDisappear { save() }
    }

    @ViewBuilder private func ways(_ id: String) -> some View {
        if let way = leaving {
            if way == .delete { Text("Delete for good?").font(.sans(13)) }
            else {
                PlainField(hint: way == .finish ? "A line for the box, if you like" : "Why it goes, if you like", text: $epitaph)
                    .font(.sans(13)).onSubmit { leave(id, way) }
            }
            HStack(spacing: 8) {
                KeyButton(title: way.rawValue, card: true) { leave(id, way) }
                KeyButton(title: "Cancel", card: true) { leaving = nil }
            }
        } else {
            HStack(spacing: 8) {
                KeyButton(title: "Finish…", card: true) { leaving = .finish }
                KeyButton(title: "Kill…", card: true) { leaving = .kill }
                Spacer()
                KeyButton(title: "Delete…", card: true) { leaving = .delete }
            }
        }
    }

    private func leave(_ id: String, _ way: Way) {
        save()
        if way == .delete { model.send("delete", id) }
        else { model.send("end", id, ["finished": way == .finish, "epitaph": epitaph]) }
        dismiss()
    }

    private func save() {
        let now = draft, before = saved
        guard !now.name.trimmingCharacters(in: .whitespaces).isEmpty, now != before else { return }
        saved = now
        var args: [String: Any] = ["name": now.name, "outcome": now.outcome, "color": now.color]
        args["id"] = id
        Task {
            do {
                let p = try await Bus.shared.write(id == nil ? "project.add" : "project.edit", args, as: Project.self)
                id = p.id
                model.selection = p.id
            } catch {
                saved = before
                model.fail(error)
            }
        }
    }
}
