import SwiftUI

// The GYSHIDO list (SPEC 3.18). The first project is set large, and dragging one to the top makes it the first.

struct ProjectsPage: View {
    @ObservedObject var store: Store
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(ViewKind.projects.title).font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink)).frame(height: 28)
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(store.projects.enumerated()), id: \.element.id) { i, p in
                            ProjectLine(store: store, project: p, index: i, width: geo.size.width)
                                .popover(isPresented: open(p.id), arrowEdge: .bottom) { ProjectCard(store: store, project: p, first: i == 0) }
                        }
                        if store.projects.isEmpty {
                            Text("Give yourself an order, such as “Finish the book”.").font(.sans(15)).foregroundStyle(Color(Theme.soft))
                        }
                        // The card of a new project hangs under the last line.
                        Color.clear.frame(height: 1)
                            .popover(isPresented: open(Store.draftID), arrowEdge: .bottom) { ProjectCard(store: store, project: nil, first: false) }
                    }
                }
                .scrollIndicators(.never)
                .scrollClipDisabled()
            }
        }
        .padding(.leading, Layout.left)
        .padding(.trailing, Layout.right)
        .background {
            Button("") { store.undo() }.keyboardShortcut("z").disabled(store.detailID != nil).opacity(0).accessibilityHidden(true)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onDisappear { store.pointed = nil }
        .onChange(of: store.detailID) { focused = store.detailID == nil }

        // Any key moves on to Today. An open card's keys reach the page too.
        .onKeyPress(phases: .down) { press in
            guard store.detailID == nil, press.modifiers.subtracting([.numericPad, .shift]).isEmpty else { return .ignored }
            store.current = .today
            return .handled
        }
    }

    private func open(_ id: String) -> Binding<Bool> {
        Binding(get: { store.detailID == id }, set: { if !$0, store.detailID == id { store.detailID = nil } })
    }
}

extension Project {
    private static let small: Set<String> = ["the", "a", "an", "my", "our", "to"]

    /// "Finish the book" as "Finish the" and "book". The first word and any small words right after the verb go
    /// in the grey column, and at least one word stays out of it.
    var parts: (verb: String, word: String) {
        let words = name.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).split(separator: " ")
        let isSmall = { (i: Int) in Self.small.contains(words[i].lowercased()) }
        var cut = words.count > 1 ? 1 : 0

        // "Clean up the shed" has a word between its verb and its article.
        if words.count > 3, !isSmall(1), isSmall(2) { cut = 2 }
        while cut > 0, cut < words.count - 1, isSmall(cut) { cut += 1 }
        return (words[..<cut].joined(separator: " "), words[cut...].joined(separator: " "))
    }
}

/// One project. The verbs end and the names start on one line down the page, so the names read on their own.
private struct ProjectLine: View {
    let store: Store
    let project: Project
    let index: Int
    let width: CGFloat
    @State private var over = false
    @State private var pointed = false

    private static let most: CGFloat = 58, least: CGFloat = 30, gap: CGFloat = 8

    var body: some View {
        let first = index == 0, count = store.projects.count
        let size: CGFloat = count < 4 ? 26 : count < 7 ? 24 : 22
        let column = min(196, width * 0.36)
        let (verb, word) = project.parts
        HStack(alignment: .firstTextBaseline, spacing: Self.gap) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                // 一、 means first. It opens every line of a dojo's rules.
                if first { Text("一、").font(.custom("HiraginoSans-W6", size: 34)).foregroundStyle(Color(Theme.now)).fixedSize() }
                Spacer(minLength: 0)
                Text(verb).font(.brutal(size)).foregroundStyle(Color(pointed && !first ? Theme.ink : Theme.soft)).minimumScaleFactor(0.5)
            }
            .frame(width: column)
            VStack(alignment: .leading, spacing: 5) {
                if first {
                    let big = word.uppercased() + (word.last?.isPunctuation == true ? "" : ".")
                    Text(big).font(.brutal(fit(big, width - column - Self.gap), .heavy)).lineLimit(3)
                    if !project.outcome.isEmpty { Text(project.outcome).font(.sans(13)).foregroundStyle(Color(Theme.soft)).lineLimit(2) }
                } else {
                    Text(word).font(.brutal(size, .medium))
                }
            }
            .foregroundStyle(Color(Theme.ink))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .padding(.top, first ? 4 : 0)
        .padding(.bottom, first ? 18 : 0)
        .frame(height: first ? nil : count < 4 ? 54 : count < 7 ? 46 : 42)
        .background {
            if over { RoundedRectangle(cornerRadius: 8).fill(Color(Theme.sel)).padding(.horizontal, -Layout.outset) }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.detailID = project.id }
        .onHover { on in
            pointed = on
            if on { store.pointed = project } else if store.pointed == project { store.pointed = nil }
        }
        .draggable(project.id)
        .dropDestination(for: String.self) { ids, _ in store.moveProject(ids.first, to: index) } isTargeted: { over = $0 }
        .accessibilityElement()
        .accessibilityLabel(project.name)
        .accessibilityValue(project.outcome)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.detailID = project.id }
    }

    /// The largest size that sets `text` on one line. Below `least` it wraps between words instead.
    private func fit(_ text: String, _ width: CGFloat) -> CGFloat {
        func size(_ s: String) -> CGFloat {
            let wide = (s as NSString).size(withAttributes: [.font: Theme.brutal(100, .heavy) ?? Theme.sans(100, .bold)]).width
            return (100 * width / wide).rounded(.down) - 1
        }
        let longest = text.split(separator: " ").map { size(String($0)) }.min() ?? Self.most
        return min(Self.most, longest, max(Self.least, size(text)))
    }
}

/// A project's line and what done looks like. It saves when it closes. A new one that never got a name is never made.
private struct ProjectCard: View {
    let store: Store
    let project: Project?
    let first: Bool
    @State private var name: String
    @State private var outcome: String
    @State private var deleting = false
    @FocusState private var naming: Bool

    init(store: Store, project: Project?, first: Bool) {
        self.store = store
        self.project = project
        self.first = first
        _name = State(initialValue: project?.name ?? "")
        _outcome = State(initialValue: project?.outcome ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PlainField(hint: "Finish the book", text: $name).font(.sans(15, .semibold)).focused($naming)
            PlainField(hint: "What done looks like", text: $outcome).font(.sans(13))
            if let project {
                HStack(spacing: 8) {
                    if !first {
                        KeyButton(title: "Put first", card: true) {
                            _ = store.moveProject(project.id, to: 0)
                            store.detailID = nil
                        }
                    }
                    KeyButton(title: "Delete", card: true) {
                        deleting = true
                        store.send("project.delete", ["id": project.id])
                        store.detailID = nil
                    }
                }
            }
        }
        .foregroundStyle(Color(Theme.ink))
        .padding(18)
        .frame(width: 300)
        .presentationBackground(Color(Theme.body))
        // The popover's window takes no keys until it has shown.
        .onAppear { if project == nil { DispatchQueue.main.async { naming = true } } }
        .onSubmit { store.detailID = nil }
        .onDisappear(perform: save)
    }

    private func save() {
        guard !deleting, !name.trimmingCharacters(in: .whitespaces).isEmpty,
              name != project?.name ?? "" || outcome != project?.outcome ?? "" else { return }
        var args: [String: Any] = ["name": name, "outcome": outcome]
        args["id"] = project?.id
        store.send(project == nil ? "project.add" : "project.edit", args)
    }
}
