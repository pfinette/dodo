import AppKit
import SwiftUI

// DETAIL
//
// The expanded card under an open todo (docs/mockups/wopr.html, Detail). The list hosts it in a row
// whose height follows `onHeight`. Title and notes save on commit or focus loss. The card keeps what
// the user typed until a save lands, so a refetch never overwrites an edit.

@MainActor
final class DetailModel: ObservableObject {
    @Published var todo: Todo
    init(_ todo: Todo) { self.todo = todo }
}

private struct CardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct NotesHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Lets a SwiftUI control find its NSView, so a menu can pop up beside it.
private final class AnchorBox { weak var view: NSView? }

private struct Anchor: NSViewRepresentable {
    let box: AnchorBox
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { box.view = v }
}

/// Lays children left to right and wraps them onto new lines.
struct Flow: SwiftUI.Layout {
    var spacing: CGFloat = 18
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(bounds.width, subviews)
        for (v, p) in zip(subviews, a.points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), anchor: .leading, proposal: .unspecified)
        }
    }

    /// Points are the vertical center of each item's line, so a tall switch and a short chip share a midline.
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var lines: [[Int]] = [[]]
        var x: CGFloat = 0, maxW: CGFloat = 0
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        for (i, s) in sizes.enumerated() {
            if x > 0, x + s.width > width { lines.append([]); x = 0 }
            lines[lines.count - 1].append(i)
            x += s.width + spacing
            maxW = max(maxW, x - spacing)
        }
        var points = [CGPoint](repeating: .zero, count: sizes.count)
        var y: CGFloat = 0
        for line in lines {
            let h = line.map { sizes[$0].height }.max() ?? 0
            var lx: CGFloat = 0
            for i in line {
                points[i] = CGPoint(x: lx, y: y + h / 2)
                lx += sizes[i].width + spacing
            }
            y += h + lineSpacing
        }
        return (points, CGSize(width: maxW, height: max(0, y - lineSpacing)))
    }
}

struct DetailHost: View {
    @ObservedObject var model: DetailModel
    @ObservedObject private var store = Store.shared
    var onHeight: (CGFloat) -> Void

    @State private var title: String
    @State private var notes: String
    @State private var baseTitle: String
    @State private var baseNotes: String
    @State private var repeatText: String
    @State private var writes = 0
    @State private var sentRepeat: String?
    @State private var scope = 0
    @State private var error: String?
    @State private var notesHeight: CGFloat = 22
    @State private var addingTag = false
    @State private var tagText = ""
    @State private var dateAnchor = AnchorBox()
    @FocusState private var titleFocus: Bool
    @FocusState private var repeatFocus: Bool
    @FocusState private var tagFocus: Bool

    private static let notesCap: CGFloat = 320

    init(model: DetailModel, onHeight: @escaping (CGFloat) -> Void) {
        self.model = model
        self.onHeight = onHeight
        let t = model.todo
        _title = State(initialValue: t.title)
        _notes = State(initialValue: t.notes)
        _baseTitle = State(initialValue: t.title)
        _baseNotes = State(initialValue: t.notes)
        _repeatText = State(initialValue: Self.seriesText(t))
    }

    private var todo: Todo { model.todo }
    private var scoped: Bool { todo.series?.active == true }
    private static func seriesText(_ t: Todo) -> String { t.series.flatMap { $0.active ? $0.text : nil } ?? "" }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
            NotesEditor(text: $notes, onCommit: commitNotes, onEscape: close, placeholder: "Notes")
                .background(GeometryReader { Color.clear.preference(key: NotesHeight.self, value: $0.size.height) })
                .frame(maxWidth: .infinity)
                .modifier(CappedScroll(height: notesHeight, cap: Self.notesCap))
                .onPreferenceChange(NotesHeight.self) { notesHeight = max($0, 22) }
                .padding(.leading, 37)
                .padding(.trailing, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            strip
        }
        .background(Color(Theme.card))
        .contentShape(Rectangle())
        .onTapGesture {}  // keeps a click on blank card from reaching the list, whose letter keys toggle tags
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Theme.cardEdge), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(GeometryReader { Color.clear.preference(key: CardHeight.self, value: $0.size.height) })
        .onPreferenceChange(CardHeight.self) { if $0 > 0 { onHeight($0) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: close)
        .background(shortcuts)
        .onChange(of: model.todo) { _, t in adopt(t) }
        .onAppear { DispatchQueue.main.async { titleFocus = true } }
        .onDisappear { commitAll() }
    }

    private var titleRow: some View {
        HStack(spacing: 10) {
            Button(action: completeAndClose) {
                Circle().strokeBorder(Color(Theme.segLit), lineWidth: 1.5).frame(width: 15, height: 15)
                    .overlay { if todo.isDone { Text("✓").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(Theme.screenDim)) } }
            }
            .buttonStyle(.plain)
            .padding(.leading, 6)
            .help("Complete (⌘K)")

            TextField("Title", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(Theme.screenText))
                .focused($titleFocus)
                .onSubmit(commitTitle)
                .onChange(of: titleFocus) { _, on in if !on { commitTitle() } }

            if todo.overdueDays > 0 && !todo.isDone {
                HStack(spacing: 6) {
                    Lamp()
                    Text("\(todo.overdueDays)D").font(.mono(11, .medium)).tracking(0.5).foregroundStyle(Color(Theme.overdueText))
                }
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    // MARK: Meta strip

    private var strip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 18) {
                Flow {
                    kv("Date") { dateChip }
                    kv("Repeat") { repeatField }
                    if scoped {
                        kv("Apply to") {
                            PositionSwitch(options: ["This one", "Whole series"], selected: scope, segmentWidth: 92) { scope = $0 }
                        }
                    }
                    kv("Tags") { tagsRow }
                }
                Spacer(minLength: 0)
                Button { moveToNote() } label: { chip(idle: true) { Text("TO NOTE") } }
                    .buttonStyle(.plain)
                    .help("Move to Notes")
            }
            // Its own line, so it never pushes the card wider than a narrow window.
            Text(provenance)
                .font(.mono(11, .medium))
                .foregroundStyle(Color(Theme.screenDim))
                .lineLimit(1)
                .truncationMode(.tail)
            if let error {
                Text(error).font(.mono(11, .medium)).foregroundStyle(Color(Theme.overdueText)).lineLimit(2)
            }
        }
        .padding(.leading, 37)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.cardEdge)).frame(height: 1) }
    }

    private var provenance: String {
        let age = todo.ageDays == 0 ? "today" : "\(todo.ageDays)D ago"
        return "Added \(age) by \(todo.source) · \(todo.id)"
    }

    private func kv<C: View>(_ cap: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 7) {
            Text(cap).font(.din(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(Theme.screenDim))
            content()
        }
    }

    private func chip<C: View>(idle: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6) { content() }
            .font(.mono(11, .medium))
            .foregroundStyle(Color(idle ? Theme.screenDim : Theme.screenText))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(Theme.chipEdge), lineWidth: 1))
    }

    private var dateChip: some View {
        Button(action: showReschedule) {
            chip(idle: todo.date == nil) { Text(dateLabel) }
        }
        .buttonStyle(.plain)
        .background(Anchor(box: dateAnchor))
        .help("Reschedule (⌘S)")
    }

    private var dateLabel: String { todo.date.map(Dates.day) ?? "None" }

    private var repeatField: some View {
        chip(idle: repeatText.isEmpty) {
            TextField("None", text: $repeatText)
                .textFieldStyle(.plain)
                .focused($repeatFocus)
                .frame(width: 130)
                .onSubmit(commitRepeat)
                .onChange(of: repeatFocus) { _, on in if !on { commitRepeat() } }
        }
        .help("Type a rule such as every 2 weeks. Empty ends the series.")
    }

    private var tagsRow: some View {
        HStack(spacing: 6) {
            ForEach(todo.tags, id: \.self) { name in
                chip {
                    if let l = store.letters[name] { TagLetterBox(letter: l) }
                    Text(name)
                    Button { removeTag(name) } label: { Text("×").foregroundStyle(Color(Theme.screenDim)) }
                        .buttonStyle(.plain)
                        .help("Remove tag")
                }
            }
            if addingTag {
                chip {
                    TextField("tag", text: $tagText)
                        .textFieldStyle(.plain)
                        .focused($tagFocus)
                        .frame(width: 80)
                        .onSubmit { addTag(tagText) }
                        .onKeyPress(.tab) {
                            guard let s = suggestions.first else { return .ignored }
                            tagText = s
                            return .handled
                        }
                        .onExitCommand { endTagEntry() }
                        .onChange(of: tagFocus) { _, on in if !on { endTagEntry() } }
                }
                ForEach(suggestions, id: \.self) { s in
                    Button { addTag(s) } label: { chip(idle: true) { Text(s) } }.buttonStyle(.plain)
                }
            } else {
                Button { addingTag = true; DispatchQueue.main.async { tagFocus = true } } label: { chip(idle: true) { Text("+") } }
                    .buttonStyle(.plain)
                    .help("Add a tag")
            }
        }
    }

    /// Existing tags the typed text starts, minus the ones already on the todo.
    private var suggestions: [String] {
        let q = tagText.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        return store.tags.map(\.name).filter { !todo.tags.contains($0) && $0.hasPrefix(q) && $0 != q }.prefix(5).map { $0 }
    }

    /// Hidden buttons carry the card's shortcuts, which work while a field has focus.
    private var shortcuts: some View {
        ZStack {
            Button("Complete", action: completeAndClose).keyboardShortcut("k", modifiers: .command)
            Button("Reschedule", action: showReschedule).keyboardShortcut("s", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Sync

    /// Takes a refetched todo into fields the user hasn't touched. Edited or saving fields stay as typed.
    private func adopt(_ t: Todo) {
        guard writes == 0 else { return }
        if title == baseTitle { title = t.title }
        baseTitle = t.title
        if notes == baseNotes { notes = t.notes }
        baseNotes = t.notes
        sentRepeat = nil
        if !repeatFocus { repeatText = Self.seriesText(t) }
    }

    // MARK: Writes

    private var scopeArg: [String: Any] { scoped ? ["scope": scope == 1 ? "all" : "this"] : [:] }

    private func send(_ cmd: String, _ args: [String: Any], done: @escaping () -> Void = {}, failed: @escaping () -> Void = {}) {
        writes += 1
        error = nil
        Task {
            do {
                try await Bus.shared.write(cmd, args)
                done()
            } catch {
                self.error = error.localizedDescription
                failed()
            }
            writes -= 1
        }
    }

    // Each commit records what it sent before the write lands. The card's several close paths
    // (⌘K, Esc, focus loss, disappearing) would otherwise send the same edit twice.

    private func commitTitle() {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != baseTitle else { return }
        if value.isEmpty { title = baseTitle; return }
        let old = baseTitle
        baseTitle = value
        title = value
        send("todo.edit", ["id": todo.id, "title": value].merging(scopeArg) { a, _ in a },
             failed: { baseTitle = old })
    }

    private func commitNotes() {
        let value = notes
        guard value != baseNotes else { return }
        let old = baseNotes
        baseNotes = value
        send("todo.edit", ["id": todo.id, "notes": value].merging(scopeArg) { a, _ in a },
             failed: { baseNotes = old })
    }

    private func commitRepeat() {
        let value = repeatText.trimmingCharacters(in: .whitespaces)
        guard value != Self.seriesText(todo), value != sentRepeat else { return }
        sentRepeat = value
        send("todo.repeat", ["id": todo.id, "repeat": value.isEmpty ? NSNull() : value],
             failed: { sentRepeat = nil; repeatText = Self.seriesText(todo) })
    }

    private func commitAll() {
        commitTitle()
        commitNotes()
        commitRepeat()
    }

    private func addTag(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        endTagEntry()
        guard !name.isEmpty, !todo.tags.contains(name.lowercased()) else { return }
        send("todo.tag", ["ids": [todo.id], "add": [name]].merging(scopeArg) { a, _ in a })
    }

    private func removeTag(_ name: String) {
        send("todo.tag", ["ids": [todo.id], "remove": [name]].merging(scopeArg) { a, _ in a })
    }

    private func endTagEntry() {
        addingTag = false
        tagText = ""
    }

    // MARK: Actions

    private func showReschedule() {
        // The list's reschedule menu acts on the selection, so make this todo the selection.
        store.selection = [todo.id]
        guard let v = dateAnchor.view else { return }
        store.showReschedule(at: NSPoint(x: 0, y: v.isFlipped ? v.bounds.maxY + 4 : -4), in: v)
    }

    private func moveToNote() {
        commitAll()
        send("todo.to_note", ["id": todo.id], done: { _ = store.closeDetail() })
    }

    private func completeAndClose() {
        commitAll()
        store.selection = [todo.id]
        store.complete()
        _ = store.closeDetail()
    }

    private func close() {
        commitAll()
        _ = store.closeDetail()
    }
}

/// Scrolls its content once it passes `cap`. Under the cap it takes exactly the content's height.
struct CappedScroll: ViewModifier {
    let height: CGFloat
    let cap: CGFloat

    func body(content: Content) -> some View {
        ScrollView(.vertical) { content }
            .scrollIndicators(height > cap ? .automatic : .never)
            .frame(height: min(height, cap))
    }
}
