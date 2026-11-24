import AppKit
import SwiftUI

// NOTE DETAIL
//
// The card under an open note (SPEC 3.9). Title and body save on commit or focus loss. A draft
// (`Store.draftID`) is created by its first non-empty commit. Edited fields survive a refetch.

@MainActor
final class NoteModel: ObservableObject {
    @Published var note: Note
    init(_ note: Note) { self.note = note }
}

private struct NoteCardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct NoteBodyHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct NoteDetailHost: View {
    @ObservedObject var model: NoteModel
    @ObservedObject private var store = Store.shared
    var onHeight: (CGFloat) -> Void

    @State private var title: String
    @State private var body_: String
    @State private var tags: [String]
    @State private var baseTitle: String
    @State private var baseBody: String
    @State private var baseTags: [String]
    @State private var writes = 0
    @State private var gone = false
    @State private var didFocus = false
    @State private var error: String?
    @State private var bodyHeight: CGFloat = 22
    @State private var addingTag = false
    @State private var tagText = ""
    @FocusState private var titleFocus: Bool
    @FocusState private var tagFocus: Bool

    private static let bodyCap: CGFloat = 320

    init(model: NoteModel, onHeight: @escaping (CGFloat) -> Void) {
        self.model = model
        self.onHeight = onHeight
        let n = model.note
        _title = State(initialValue: n.title)
        _body_ = State(initialValue: n.body)
        _tags = State(initialValue: n.tags)
        _baseTitle = State(initialValue: n.title)
        _baseBody = State(initialValue: n.body)
        _baseTags = State(initialValue: n.tags)
    }

    private var note: Note { model.note }
    private var isDraft: Bool { note.id == Store.draftID }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Title (optional)", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(Theme.screenText))
                .focused($titleFocus)
                .onSubmit { save(); focusBody() }
                .onKeyPress(.tab) { save(); focusBody(); return .handled }
                .onChange(of: titleFocus) { _, on in if !on { save() } }
                .padding(.leading, 18)
                .padding(.trailing, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            NotesEditor(text: $body_, onCommit: save, onEscape: close, placeholder: "Write a note")
                .background(GeometryReader { Color.clear.preference(key: NoteBodyHeight.self, value: $0.size.height) })
                .frame(maxWidth: .infinity)
                .modifier(CappedScroll(height: bodyHeight, cap: Self.bodyCap))
                .onPreferenceChange(NoteBodyHeight.self) { bodyHeight = max($0, 44) }
                .padding(.leading, 18)
                .padding(.trailing, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            strip
        }
        .background(Color(Theme.card))
        .contentShape(Rectangle())
        .onTapGesture {}
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Theme.cardEdge), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(GeometryReader { Color.clear.preference(key: NoteCardHeight.self, value: $0.size.height) })
        .onPreferenceChange(NoteCardHeight.self) { if $0 > 0 { onHeight($0) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: close)
        .onChange(of: model.note) { _, n in adopt(n) }
        .onAppear {
            // A list reload re-adds this view, so only the first appearance takes focus.
            guard !didFocus else { return }
            didFocus = true
            DispatchQueue.main.async { titleFocus = true }
        }
        .onDisappear { if !gone { save() } }
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 18) {
                Flow { kv("Tags") { tagsRow } }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    HWButton(title: note.pinned ? "Unpin" : "Pin", enabled: !isDraft) { edit(["pinned": !note.pinned]) }
                    HWButton(title: note.archived ? "Unarchive" : "Archive", enabled: !isDraft) { edit(["archived": !note.archived], leaves: true) }
                    HWButton(title: "To todo", enabled: !isDraft) { toTodo() }
                    HWButton(title: "Delete", enabled: !isDraft) { delete() }
                }
            }
            if let error {
                Text(error).font(.mono(11, .medium)).foregroundStyle(Color(Theme.overdueText)).lineLimit(2)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.cardEdge)).frame(height: 1) }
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

    private var tagsRow: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { name in
                chip {
                    if let l = store.letters[name] { TagLetterBox(letter: l) }
                    Text(name)
                    Button { tags.removeAll { $0 == name }; save() } label: { Text("×").foregroundStyle(Color(Theme.screenDim)) }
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

    /// Existing tags the typed text starts, minus the ones already on the note.
    private var suggestions: [String] {
        let q = tagText.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        return store.tags.map(\.name).filter { !tags.contains($0) && $0.hasPrefix(q) && $0 != q }.prefix(5).map { $0 }
    }

    // MARK: Sync

    /// Takes a refetched note into fields the user hasn't touched.
    private func adopt(_ n: Note) {
        guard writes == 0 else { return }
        if title == baseTitle { title = n.title }
        baseTitle = n.title
        if body_ == baseBody { body_ = n.body }
        baseBody = n.body
        if tags == baseTags { tags = n.tags }
        baseTags = n.tags
    }

    // MARK: Writes

    private func fail(_ e: Error) { error = e.localizedDescription }

    /// Saves changed fields. A draft is created once it has a title or body.
    private func save() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = body_
        let tg = tags
        if isDraft {
            guard writes == 0, !t.isEmpty || !b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            writes += 1
            error = nil
            Task {
                defer { writes -= 1 }
                do {
                    let v = try await Bus.shared.write("note.add", ["title": t, "body": b, "tags": tg])
                    let data = try JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed])
                    let created = try Bus.decoder.decode(Note.self, from: data)
                    baseTitle = t; baseBody = b; baseTags = tg; title = t
                    // The model takes the real note first, so the list keeps this card's view.
                    model.note = created
                    store.detailID = created.id
                    store.reload()
                    writes -= 1; defer { writes += 1 }
                    save()
                } catch { fail(error) }
            }
            return
        }
        var args: [String: Any] = [:]
        if t != baseTitle { args["title"] = t }
        if b != baseBody { args["body"] = b }
        if tg != baseTags { args["tags"] = tg }
        guard !args.isEmpty, !gone else { return }
        args["id"] = note.id
        writes += 1
        error = nil
        Task {
            defer { writes -= 1 }
            do {
                try await Bus.shared.write("note.edit", args)
                if args["title"] != nil { baseTitle = t; title = t }
                if args["body"] != nil { baseBody = b }
                if args["tags"] != nil { baseTags = tg }
            } catch { fail(error) }
        }
    }

    /// A one-field write. `leaves` closes the card, for changes that drop the note from this list.
    private func edit(_ fields: [String: Any], leaves: Bool = false) {
        save()
        if leaves { gone = true }
        Task {
            do {
                try await Bus.shared.write("note.edit", fields.merging(["id": note.id]) { a, _ in a })
                if leaves { _ = store.closeDetail() }
            } catch { gone = false; fail(error) }
        }
    }

    private func toTodo() {
        save()
        gone = true
        Task {
            do {
                try await Bus.shared.write("note.to_todo", ["id": note.id])
                _ = store.closeDetail()
            } catch { gone = false; fail(error) }
        }
    }

    private func delete() {
        gone = true
        Task {
            do {
                try await Bus.shared.write("note.delete", ["id": note.id])
                _ = store.closeDetail()
            } catch { gone = false; fail(error) }
        }
    }

    private func addTag(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        endTagEntry()
        guard !name.isEmpty, !tags.contains(name) else { return }
        tags.append(name)
        save()
    }

    private func endTagEntry() {
        addingTag = false
        tagText = ""
    }

    /// Moves the caret into the body editor, the only text view in the window.
    private func focusBody() {
        func find(_ v: NSView) -> NSView? {
            if v is WoprTextView { return v }
            for c in v.subviews { if let f = find(c) { return f } }
            return nil
        }
        // Creating a draft reloads the list, which drops focus, so focus again once it settles.
        for delay in [0.0, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let w = NSApp.keyWindow, let tv = w.contentView.flatMap(find) else { return }
                w.makeFirstResponder(tv)
            }
        }
    }

    private func close() {
        save()
        _ = store.closeDetail()
    }
}
