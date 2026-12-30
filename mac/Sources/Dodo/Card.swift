import SwiftUI
import TextKit

// Pieces of the todo card.

struct CardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Height of the card's text editor, which grows with its text up to a cap.
struct EditorHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// One fact of a card, as in "Date  Fri 27 Nov".
struct CardField<C: View>: View {
    let caption: String
    @ViewBuilder let content: C

    init(_ caption: String, @ViewBuilder _ content: () -> C) {
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(caption).foregroundStyle(Color(Theme.soft)).frame(width: 64, alignment: .leading)
            content.foregroundStyle(Color(Theme.ink))
        }
        .font(.sans(13))
        .frame(minHeight: 24)
    }
}

/// The fill behind an opened todo. It reaches as far as a selected row and swallows clicks, so a
/// click on blank card doesn't reach the list, whose letter keys toggle tags.
struct CardFill: ViewModifier {
    let onHeight: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content
            .tint(Color(Theme.ink))
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(Theme.sel)))
            .contentShape(Rectangle())
            .onTapGesture {}
            .padding(.leading, Layout.left - Layout.outset)
            .padding(.trailing, Layout.right - Layout.outset)
            .padding(.vertical, 8)
            .background(GeometryReader { Color.clear.preference(key: CardHeight.self, value: $0.size.height) })
            .onPreferenceChange(CardHeight.self) { if $0 > 0 { onHeight($0) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A tag's name. Pointing at it shows the × that removes it.
private struct TagName: View {
    let name: String
    let remove: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 3) {
            Text(name)
            Button(action: remove) { Text("×").foregroundStyle(Color(Theme.soft)).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .opacity(over ? 1 : 0)
                .help("Remove tag")
                .accessibilityLabel("Remove \(name)")
        }
        .onHover { over = $0 }
    }
}

/// A card's tags, with an Add that opens entry and suggests existing tags.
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
        Flow(spacing: 5, lineSpacing: 4) {
            ForEach(tags, id: \.self) { name in TagName(name: name) { remove(name) } }
            if adding {
                TextField("Tag", text: $text)
                    .textFieldStyle(.plain)
                    .tint(Color(.caret))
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
                ForEach(suggestions, id: \.self) { s in
                    Button { commit(s) } label: { Text(s).foregroundStyle(Color(Theme.soft)).padding(.trailing, 7) }.buttonStyle(.plain)
                }
            } else {
                Button { adding = true; DispatchQueue.main.async { focus = true } } label: { Text("Add").foregroundStyle(Color(Theme.soft)) }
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
