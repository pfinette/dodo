import SwiftUI

// The compact layout. The whole window is the screen, so there are no boxes, rules or LCDs.
// Views sit on a slightly darker panel on the left with their ⌘-number and FOCUS. The list fills
// the rest, with three text keys in its footer. The list, rows and cards are shared with the classic layout.

struct CompactWindow: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var bus = Bus.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 34)
                CompactNav(store: store).frame(maxHeight: .infinity)
                HStack {
                    TextKey(title: "Focus \(store.focus ?? "off")", help: "Show one tag's todos only") { store.showFocusMenu() }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 20)
                .frame(height: 40)
            }
            .frame(width: 172)
            .background(Color(Theme.sidebar))
            VStack(spacing: 0) {
                CompactStrip(store: store, bus: bus)
                ListView(store: store).padding(.leading, 8)
                CompactFooter(store: store)
            }
        }
        .background(Color(Theme.screen))
        .ignoresSafeArea()
        .frame(minWidth: 620, minHeight: 420)
        .sheet(isPresented: $store.showKeys) { KeysSheet(store: store) }
        .onAppear {
            // The window restores its last size, which may be the classic one. Fit it once.
            guard !UserDefaults.standard.bool(forKey: "compactFitted") else { return }
            UserDefaults.standard.set(true, forKey: "compactFitted")
            DispatchQueue.main.async { fitWindow(classic: false) }
        }
    }
}

/// A tracked uppercase word, as printed on the device.
private struct Word: View {
    let text: String
    var color = Theme.screenDim
    init(_ text: String, _ color: NSColor = Theme.screenDim) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text).font(.din(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(color)).lineLimit(1)
    }
}

/// Status on the right of the title bar. Each word shows only when it has something to say.
private struct CompactStrip: View {
    @ObservedObject var store: Store
    @ObservedObject var bus: Bus

    var body: some View {
        let counts = store.counts
        HStack(spacing: 18) {
            Spacer()
            if !bus.online {
                Word("Core offline", Theme.overdueText)
            } else if let s = store.status {
                Word(s).frame(maxWidth: 280, alignment: .trailing)
            }
            if let f = store.focus { Word("Focus \(f)", Theme.screenText) }
            if let over = counts?.overdue, over > 0 { Word("\(over) overdue", Theme.overdueText) }
            // Today's title row shows the plan itself.
            if let total = counts?.planTotal, total > 0, store.current != .today {
                Word("Plan \(counts?.planDone ?? 0)/\(total)", Theme.accentText)
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .frame(height: 34)
    }
}

private struct CompactNav: View {
    @ObservedObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ViewKind.builtins.enumerated()), id: \.offset) { i, kind in
                    CompactNavItem(store: store, kind: kind, key: ViewKind.key(i))
                }
                if !store.pinnedTags.isEmpty {
                    Color.clear.frame(height: 16)
                    ForEach(store.pinnedTags) { tag in CompactNavItem(store: store, kind: .tag(tag.name), key: nil) }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never)
    }
}

/// One view: its ⌘-number (or tag letter), its name and its count. The current one is set bold.
private struct CompactNavItem: View {
    @ObservedObject var store: Store
    let kind: ViewKind
    let key: String?

    var body: some View {
        let selected = store.current == kind
        HStack(spacing: 10) {
            Group {
                if case .tag(let name) = kind {
                    if let l = store.letters[name] { TagLetterBox(letter: l) }
                } else if let key {
                    Text(key).font(.mono(11, selected ? .bold : .regular))
                        .foregroundStyle(Color(selected ? Theme.screenText : Theme.screenFaint))
                }
            }
            .frame(width: 14, alignment: .leading)
            Text(kind.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(Color(Theme.screenText)).lineLimit(1)
            Spacer(minLength: 0)
            if let n = store.count(for: kind), n > 0 {
                Text("\(n)").font(.mono(11)).foregroundStyle(Color(Theme.screenDim))
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 26)
        .contentShape(Rectangle())
        .onTapGesture { store.current = kind }
        .help(key.map { "⌘\($0)" } ?? "")
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct CompactFooter: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 22) {
            if store.lastPull != nil {
                TimelineView(.periodic(from: .now, by: 20)) { _ in Word("Phone \(pullText)") }
            }
            Spacer()
            TextKey(title: "New", help: "⌘N") { store.newItem() }
            TextKey(title: "Search", help: "⌘F") { store.onSearch() }
            TextKey(title: "Plan", help: "⌘⇧I", signal: true) { store.onPlan() }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .frame(height: 40)
    }

    private var pullText: String {
        guard let t = store.lastPull else { return "" }
        let m = Int(Date().timeIntervalSince(t) / 60)
        return m < 1 ? "now" : "\(m) min"
    }
}

/// A word that works as a button. Plan is the one key that carries the signal color.
struct TextKey: View {
    let title: String
    let help: String
    var signal = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(TextKeyStyle(color: signal ? Theme.accentText : Theme.screenText))
            .help(help)
    }
}

private struct TextKeyStyle: ButtonStyle {
    let color: NSColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.din(11))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Color(color).opacity(configuration.isPressed ? 0.5 : 1))
            .frame(minHeight: 28)
            .contentShape(Rectangle())
    }
}
