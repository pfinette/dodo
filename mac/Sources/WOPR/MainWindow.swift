import SwiftUI

// The window: title strip, VIEWS side screen, main screen and the control row.

struct MainWindow: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var bus = Bus.shared

    var body: some View {
        VStack(spacing: 0) {
            TitleStrip(store: store, bus: bus)
            HStack(spacing: 10) {
                Sidebar(store: store).frame(width: 210)
                ScreenBox { ListView(store: store) }
            }
            .padding(.horizontal, 12)
            ControlRow(store: store)
        }
        .background(Color(Theme.face))
        .ignoresSafeArea()
        .frame(minWidth: 940, minHeight: 520)
        .sheet(isPresented: $store.showKeys) { KeysSheet(store: store) }
    }
}

struct TitleStrip: View {
    @ObservedObject var store: Store
    @ObservedObject var bus: Bus

    var body: some View {
        let counts = store.counts
        HStack(spacing: 14) {
            Text("WOPR").font(.din(15)).tracking(3).foregroundStyle(Color(Theme.ink))
            if let f = store.focus {
                Text("FOCUS \(f)").font(.din(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(Theme.dimLabel))
            }
            Spacer()
            if !bus.online {
                LCD { Text("Core offline").foregroundStyle(Color(Theme.overdueText)) }
            } else if let s = store.status {
                LCD { Text(s) }.frame(maxWidth: 360)
            }
            let done = counts?.planDone ?? 0, total = counts?.planTotal ?? 0
            LCD { Text("Plan"); Text("\(done)/\(total)").foregroundStyle(Color(total > 0 ? Theme.accentText : Theme.screenDim)) }
            let over = counts?.overdue ?? 0
            LCD {
                Text("Overdue")
                if over > 0 { Lamp() }
                Text("\(over)").foregroundStyle(Color(over > 0 ? Theme.overdueText : Theme.screenDim))
            }
        }
        .padding(.leading, 80)
        .padding(.trailing, 12)
        .frame(height: 32)
    }
}

struct Sidebar: View {
    @ObservedObject var store: Store

    var body: some View {
        ScreenBox {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Cap("Views")
                    ForEach(ViewKind.builtins, id: \.self) { kind in
                        NavItem(store: store, kind: kind)
                    }
                    if !store.pinnedTags.isEmpty {
                        Divider().overlay(Color(Theme.rowLine)).padding(.horizontal, 14).padding(.vertical, 8)
                        Cap("Tags")
                        ForEach(store.pinnedTags) { tag in NavItem(store: store, kind: .tag(tag.name)) }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }
}

struct Cap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.mono(10, .medium)).tracking(1.4).textCase(.uppercase)
            .foregroundStyle(Color(Theme.screenDim))
            .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 6)
    }
}

struct NavItem: View {
    @ObservedObject var store: Store
    let kind: ViewKind

    var body: some View {
        let selected = store.current == kind
        HStack(spacing: 10) {
            if case .tag(let name) = kind {
                if let l = store.letters[name] { TagLetterBox(letter: l) } else { Color.clear.frame(width: 14, height: 14) }
            } else {
                Text(kind.glyph).font(.mono(11)).foregroundStyle(Color(Theme.screenDim)).frame(width: 14)
            }
            Text(kind.title).font(.system(size: 13)).foregroundStyle(Color(Theme.screenText)).lineLimit(1)
            Spacer(minLength: 0)
            if let n = store.count(for: kind) {
                Text("\(n)").font(.mono(11, .medium)).foregroundStyle(Color(Theme.screenDim))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(selected ? Color(Theme.rowSel) : .clear)
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Color(Theme.screenText)).frame(width: 2) } }
        .contentShape(Rectangle())
        .onTapGesture { store.current = kind }
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct ControlRow: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(alignment: .bottom, spacing: 22) {
            Printed("Focus") {
                PositionSwitch(options: ["Off", store.focus ?? "Tag ▾"], selected: store.focus == nil ? 0 : 1) { i in
                    if i == 0 { store.setFocus(nil) } else { store.showFocusMenu() }
                }
            }
            Printed("⌘N") { HWButton(title: "New") { store.newItem() } }
            Printed("⌘F") { HWButton(title: "Search") { store.onSearch() } }
            Spacer()
            Printed("Phone pull") {
                TimelineView(.periodic(from: .now, by: 20)) { _ in
                    LCD(height: 24, minWidth: 64) { Text(pullText) }
                }
            }
            Printed("Inbox") {
                let n = store.counts?.inbox ?? 0
                LCD(height: 24, minWidth: 64) { Text("\(n)").foregroundStyle(Color(n > 0 ? Theme.screenText : Theme.screenDim)) }
            }
            Printed("⌘⇧I") { HWButton(title: "Plan", signal: true) { store.onPlan() } }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .frame(height: 76, alignment: .bottom)
    }

    private var pullText: String {
        guard let t = store.lastPull else { return "Off" }
        let m = Int(Date().timeIntervalSince(t) / 60)
        return m < 1 ? "Now" : "\(m) min"
    }
}
