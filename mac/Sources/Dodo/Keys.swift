import SwiftUI

// The keyboard shortcuts sheet (⌘/). Keep it in step with the key handlers it lists.

private typealias Section = (title: String, keys: [(String, String)])

private let anywhere: Section = ("Anywhere", [
    ("⌃Space", "Quick entry, from any app"),
    ("⌘N", "New todo, or a project in GYSHIDO"),
    ("⌘F", "Search"),
    ("⌘P", "Command palette"),
    ("⌘0", "The week"),
    ("⌘J", "GYSHIDO"),
    ("⌘[ ⌘]", "Earlier or later week"),
    ("⌘1–⌘\(ViewKind.key(ViewKind.builtins.count - 1))", "Today, Anytime, Scheduled"),
    ("⌘/", "These shortcuts"),
])

private let list: Section = ("List", [
    ("↑ ↓ J K", "Move"),
    ("↩", "Open the card"),
    ("Esc", "Close the card"),
    ("⌘K", "Complete"),
    ("⌘⇧K", "Mark waiting, or open again"),
    ("⌘T", "Date today"),
    ("⌘S", "Reschedule"),
    ("⌫", "Delete"),
    ("⌘Z", "Undo"),
    ("1–6", "Rank for today, same key takes it off"),
    ("0", "Take the rank off"),
])

private let card: Section = ("Card", [
    ("⇥", "Accept a tag suggestion"),
    ("⌘↩", "Save the notes"),
    ("⌘K ⌘S ⌘T", "Complete, reschedule, date today"),
    ("Esc", "Close"),
])

private let quickEntry: Section = ("Quick entry", [
    ("↩", "Save"),
    ("⇥", "Go to notes"),
    ("⇧⇥", "Back to the title"),
    ("⌘↩", "Save from notes"),
    ("Esc", "Cancel"),
])

private let palette: Section = ("Palette", [
    ("↑ ↓", "Move, or ⌃N ⌃P"),
    ("↩", "Run"),
    ("Esc", "Close"),
])

/// A section caption on the sheet.
struct Cap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).meta()
            .padding(.top, 4).padding(.bottom, 6)
    }
}

struct KeysSheet: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss

    /// The panel is all screen, like the main window.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keyboard").font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink))
            columns
            HStack {
                Spacer()
                KeyButton(title: "Close", help: "Esc") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: 640)
        .background(Color(Theme.body))
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: 32) {
            column { group(anywhere); group(list); tagGroup }
            column { group(card); group(quickEntry); group(palette) }
        }
    }

    private func column(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func group(_ s: Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Cap(s.title)
            ForEach(s.keys, id: \.0) { key, what in
                row { Text(key).font(.sans(13)).foregroundStyle(Color(Theme.ink)) } what: { what }
            }
        }
    }

    /// Tag letters toggle a tag on the selected todos. They come from the database, so they're listed live.
    private var tagGroup: some View {
        let letters = store.letters.sorted { $0.value < $1.value }
        return VStack(alignment: .leading, spacing: 0) {
            Cap("Tag letters")
            if letters.isEmpty {
                row { Text("—").meta() } what: { "No tag has a letter" }
            }
            ForEach(letters, id: \.key) { name, letter in
                row { Text(letter.uppercased()).font(.sans(13)).foregroundStyle(Color(Theme.ink)) } what: { "Toggle \(name)" }
            }
        }
    }

    private func row(@ViewBuilder key: () -> some View, what: () -> String) -> some View {
        HStack(spacing: 10) {
            key().frame(width: 64, alignment: .leading)
            Text(what()).font(.sans(13)).foregroundStyle(Color(Theme.soft)).lineLimit(1)
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
    }
}
