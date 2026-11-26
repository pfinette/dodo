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
    @State private var bodyHeight: CGFloat = 22
    @FocusState private var titleFocus: Bool

    private static let bodyCap: CGFloat = 320

    init(model: NoteModel, onHeight: @escaping (CGFloat) -> Void) {
        self.model = model
        self.onHeight = onHeight
        let n = model.note
        let kept = Store.shared.takeUnsaved(n.id)
        _title = State(initialValue: kept?.title ?? n.title)
        _body_ = State(initialValue: kept?.body ?? n.body)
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
                .background(GeometryReader { Color.clear.preference(key: EditorHeight.self, value: $0.size.height) })
                .frame(maxWidth: .infinity)
                .modifier(CappedScroll(height: bodyHeight, cap: Self.bodyCap))
                .onPreferenceChange(EditorHeight.self) { bodyHeight = max($0, 44) }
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
        .background(GeometryReader { Color.clear.preference(key: CardHeight.self, value: $0.size.height) })
        .onPreferenceChange(CardHeight.self) { if $0 > 0 { onHeight($0) } }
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
                Flow { CardField("Tags") { TagChips(tags: tags, add: { tags.append($0); save() }, remove: { name in tags.removeAll { $0 == name }; save() }) } }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    HWButton(title: note.pinned ? "Unpin" : "Pin", enabled: !isDraft) { edit(["pinned": !note.pinned]) }
                    HWButton(title: note.archived ? "Unarchive" : "Archive", enabled: !isDraft) { edit(["archived": !note.archived], leaves: true) }
                    HWButton(title: "To todo", enabled: !isDraft) { toTodo() }
                    HWButton(title: "Delete", enabled: !isDraft) { delete() }
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.cardEdge)).frame(height: 1) }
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

    /// Errors go to the window's status line, which outlives a card that closed mid-write. Text the
    /// closed card couldn't save goes back to the Store, which reopens the card with it.
    private func fail(_ e: Error, id: String = "", title: String? = nil, body: String? = nil) {
        Store.shared.flash(e.localizedDescription)
        if store.detailID != id, title != nil || body != nil { store.keepUnsaved(id, title: title, body: body) }
    }

    /// Saves changed fields. A draft is created once it has a title or body.
    private func save() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = body_
        let tg = tags
        if isDraft {
            guard writes == 0, !t.isEmpty || !b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            writes += 1
            Task {
                defer { writes -= 1 }
                do {
                    let created = try await Bus.shared.write("note.add", ["title": t, "body": b, "tags": tg], as: Note.self)
                    baseTitle = t; baseBody = b; baseTags = tg; title = t
                    // The model takes the real note first, so the list keeps this card's view.
                    model.note = created
                    // Esc may close the draft while it saves. The new note then stays closed.
                    if store.detailID == Store.draftID { store.detailID = created.id }
                    store.reload()
                    writes -= 1; defer { writes += 1 }
                    save()
                } catch { fail(error, id: Store.draftID, title: t, body: b) }
            }
            return
        }
        var args: [String: Any] = [:]
        if t != baseTitle { args["title"] = t }
        if b != baseBody { args["body"] = b }
        if tg != baseTags { args["tags"] = tg }
        guard !args.isEmpty, !gone else { return }
        let id = note.id
        args["id"] = id
        writes += 1
        Task {
            defer { writes -= 1 }
            do {
                try await Bus.shared.write("note.edit", args)
                if args["title"] != nil { baseTitle = t; title = t }
                if args["body"] != nil { baseBody = b }
                if args["tags"] != nil { baseTags = tg }
            } catch { fail(error, id: id, title: args["title"] as? String, body: args["body"] as? String) }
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

    /// Moves the caret into the body editor, the only text view in the window.
    private func focusBody() {
        func find(_ v: NSView) -> NSView? {
            if v is TextView { return v }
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
