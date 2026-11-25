import SwiftUI

// The keyboard shortcuts sheet (⌘/). Keep it in step with the key handlers it lists.

private typealias Section = (title: String, keys: [(String, String)])

private let anywhere: Section = ("Anywhere", [
    ("⌃Space", "Quick entry, from any app"),
    ("⌘N", "New todo or note"),
    ("⌘F", "Search"),
    ("⌘P", "Command palette"),
    ("⌘⇧I", "Plan tomorrow"),
    ("⌘1–⌘9", "Go to Inbox … Trash"),
    ("⌘/", "These shortcuts"),
])

private let list: Section = ("List", [
    ("↩", "Open the card"),
    ("Esc", "Close the card"),
    ("⌘K", "Complete"),
    ("⌘T", "Date today"),
    ("⌘S", "Reschedule"),
    ("⌫", "Delete"),
    ("⌘Z", "Undo"),
    ("⌥↑ ⌥↓", "Rank in today's plan"),
])

private let card: Section = ("Card", [
    ("⇥", "Accept a tag suggestion"),
    ("⌘↩", "Save the notes"),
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

private let planning: Section = ("Planning", [
    ("↑ ↓", "Move"),
    ("↩ Space", "Pick or unpick"),
    ("⇥", "Jump to plan and back"),
    ("⌥↑ ⌥↓", "Rank the plan"),
    ("T", "Date today"),
    ("N", "Move to Notes"),
    ("R", "Reschedule, then 1–4"),
    ("⌫", "Delete, or drop from plan"),
    ("/ ⌘F", "Search"),
    ("⌘↩", "Commit the plan"),
    ("Esc", "Clear search, or close"),
])

struct KeysSheet: View {
    @ObservedObject var store: Store

    var body: some View {
        if Layout.compact { compact } else { classic }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: 28) {
            column { group(anywhere); group(list); tagGroup }
            column { group(card); group(quickEntry); group(palette) }
            column { group(planning) }
        }
    }

    private var classic: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("KEYBOARD").font(.din(15)).tracking(3).foregroundStyle(Color(Theme.ink))
            ScreenBox { columns.padding(.horizontal, 6).padding(.vertical, 12) }
            HStack {
                Spacer()
                Printed("Esc") {
                    HWButton(title: "Close") { store.showKeys = false }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(16)
        .frame(width: 860)
        .background(Color(Theme.face))
    }

    /// The compact sheet is all screen, like its window.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keyboard").font(.system(size: 22, weight: .bold)).foregroundStyle(Color(Theme.screenText))
                .padding(.horizontal, 14)
            columns
            HStack {
                Spacer()
                TextKey(title: "Close", help: "Esc") { store.showKeys = false }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 18)
        .frame(width: 820)
        .background(Color(Theme.screen))
    }

    private func column(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func group(_ s: Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Cap(s.title)
            ForEach(s.keys, id: \.0) { key, what in
                row { Text(key).font(.mono(11, .medium)).foregroundStyle(Color(Theme.screenText)) } what: { what }
            }
        }
    }

    /// Tag letters toggle a tag on the selected todos. They come from the database, so they're listed live.
    private var tagGroup: some View {
        let letters = store.letters.sorted { $0.value < $1.value }
        return VStack(alignment: .leading, spacing: 0) {
            Cap("Tag letters")
            if letters.isEmpty {
                row { Text("—").font(.mono(11)).foregroundStyle(Color(Theme.screenDim)) } what: { "No tag has a letter" }
            }
            ForEach(letters, id: \.key) { name, letter in
                row { TagLetterBox(letter: letter) } what: { "Toggle \(name)" }
            }
        }
    }

    private func row(@ViewBuilder key: () -> some View, what: () -> String) -> some View {
        HStack(spacing: 10) {
            key().frame(width: 64, alignment: .leading)
            Text(what()).font(.system(size: 12)).foregroundStyle(Color(Theme.screenText)).lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(height: 20)
        .accessibilityElement(children: .combine)
    }
}
