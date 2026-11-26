import SwiftUI

// Pieces the todo card and the note card share.

struct CardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Height of the card's text editor, which grows with its text up to a cap.
struct EditorHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A small caption beside its value, as in "DATE  Tomorrow".
struct CardField<C: View>: View {
    let caption: String
    @ViewBuilder let content: C

    init(_ caption: String, @ViewBuilder _ content: () -> C) {
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(caption).font(.din(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(Theme.screenDim))
            content
        }
    }
}

/// An outlined chip. `idle` dims it, for empty values and actions.
struct Chip<C: View>: View {
    var idle = false
    @ViewBuilder let content: C

    init(idle: Bool = false, @ViewBuilder _ content: () -> C) {
        self.idle = idle
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 6) { content }
            .font(.mono(11, .medium))
            .foregroundStyle(Color(idle ? Theme.screenDim : Theme.screenText))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(Theme.chipEdge), lineWidth: 1))
    }
}

/// A card's tags as chips, with a + chip that opens entry and suggests existing tags.
/// Names reach `add` lowercased, without "#", and only when the card doesn't have them yet.
struct TagChips: View {
    let tags: [String]
    let add: (String) -> Void
    let remove: (String) -> Void

    @ObservedObject private var store = Store.shared
    @State private var adding = false
    @State private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { name in
                Chip {
                    if let l = store.letters[name] { TagLetterBox(letter: l) }
                    Text(name)
                    Button { remove(name) } label: { Text("×").foregroundStyle(Color(Theme.screenDim)) }
                        .buttonStyle(.plain)
                        .help("Remove tag")
                }
            }
            if adding {
                Chip {
                    TextField("tag", text: $text)
                        .textFieldStyle(.plain)
                        .focused($focus)
                        .frame(width: 80)
                        .onSubmit { commit(text) }
                        .onKeyPress(.tab) {
                            guard let s = suggestions.first else { return .ignored }
                            text = s
                            return .handled
                        }
                        .onExitCommand { end() }
                        .onChange(of: focus) { _, on in if !on { end() } }
                }
                ForEach(suggestions, id: \.self) { s in
                    Button { commit(s) } label: { Chip(idle: true) { Text(s) } }.buttonStyle(.plain)
                }
            } else {
                Button { adding = true; DispatchQueue.main.async { focus = true } } label: { Chip(idle: true) { Text("+") } }
                    .buttonStyle(.plain)
                    .help("Add a tag")
            }
        }
    }

    /// Existing tags the typed text starts, minus the ones already on the card.
    private var suggestions: [String] {
        let q = Self.clean(text)
        return store.tags.map(\.name).filter { !tags.contains($0) && $0.hasPrefix(q) && $0 != q }.prefix(5).map { $0 }
    }

    private func commit(_ raw: String) {
        let name = Self.clean(raw)
        end()
        guard !name.isEmpty, !tags.contains(name) else { return }
        add(name)
    }

    private func end() {
        adding = false
        text = ""
    }

    private static func clean(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
    }
}
