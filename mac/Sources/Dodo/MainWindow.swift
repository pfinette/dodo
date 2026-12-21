import SwiftUI

// The main window. The views sit on a slightly darker sidebar, the list or the GYSHIDO page fills the rest, and
// three buttons sit under it.

struct MainWindow: View {
    @ObservedObject var store = Store.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(store: store).frame(width: 160).background(Color(Theme.side))
            VStack(spacing: 0) {
                Group {
                    if store.current == .projects { ProjectsPage(store: store) } else { ListView(store: store) }
                }
                .padding(.top, 56)
                Footer(store: store)
            }
        }
        .background(Color(Theme.body))
        .ignoresSafeArea()
        .frame(minWidth: 620, minHeight: 420)
        .background(TopRight())
        // The shortcuts open in their own window. A sheet wider than this window blocked dragging and Quit.
        .onChange(of: store.showKeys) { _, show in
            guard show else { return }
            openWindow(id: "keys")
            store.showKeys = false
        }
        .onAppear {
            AppDelegate.openMain = { [openWindow] in openWindow(id: "main") }
            store.onWeek = { [openWindow] in openWindow(id: "week") }
            // Dev aid: DODO_OPEN=week|projects shows that at launch, for screenshots.
            switch ProcessInfo.processInfo.environment["DODO_OPEN"] {
            case "week": DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { openWindow(id: "week") }
            case "projects": store.current = .projects
            default: break
            }
        }
    }
}

/// Snaps the main window to the top right of the main screen each time it opens. It keeps its size.
private struct TopRight: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Snapper() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Snapper: NSView {
        static let gap: CGFloat = 12
        private var closed = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }

            // SwiftUI restores the saved frame after this, so snap on the next turn.
            DispatchQueue.main.async { [weak self] in self?.snap() }

            // SwiftUI keeps the closed window and shows it again on reopen, so snap when it comes back.
            let nc = NotificationCenter.default
            nc.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                self?.closed = true
            }
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
                guard let self, closed else { return }
                closed = false
                snap()
            }
        }

        private func snap() {
            guard let w = window, let screen = NSScreen.screens.first else { return }
            let vis = screen.visibleFrame
            w.setFrameTopLeftPoint(NSPoint(x: vis.maxX - w.frame.width - Self.gap, y: vis.maxY - Self.gap))
        }
    }
}

private struct Sidebar: View {
    @ObservedObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ViewKind.builtins.enumerated()), id: \.offset) { i, kind in
                    if kind == .notes { NavItem(store: store, kind: .projects, help: "⌘J").padding(.top, 20) }
                    if kind != .untagged { item(kind, i) }
                }
                if !store.pinnedTags.isEmpty || showsUntagged { Color.clear.frame(height: 20) }
                ForEach(store.pinnedTags) { tag in NavItem(store: store, kind: .tag(tag.name), help: "") }
                if showsUntagged, let i = ViewKind.builtins.firstIndex(of: .untagged) { item(.untagged, i) }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.never)
        .padding(.top, 56)
    }

    /// Untagged comes last, so it can come and go without moving another row. It stays while it is open.
    private var showsUntagged: Bool { store.needsSorting(.untagged) || store.current == .untagged }

    private func item(_ kind: ViewKind, _ index: Int) -> NavItem {
        NavItem(store: store, kind: kind, help: "⌘\(ViewKind.key(index))")
    }
}

/// One view. The current one is bold and in ink. A pile with something to sort has a dot in the margin.
private struct NavItem: View {
    @ObservedObject var store: Store
    let kind: ViewKind
    let help: String

    var body: some View {
        let selected = store.current == kind
        let needsSorting = store.needsSorting(kind)
        let tone = Color(selected ? Theme.ink : Theme.soft)
        Text(kind.title).font(.sans(15, selected ? .semibold : .regular))
            .foregroundStyle(tone).lineLimit(1)
            .padding(.leading, 24)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
            .overlay(alignment: .leading) {
                if needsSorting {
                    // Akkurat's capitals center half a point above the row's middle.
                    Circle().fill(tone).frame(width: 6, height: 6).padding(.leading, 11).offset(y: Theme.akkurat ? -0.5 : 0)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { store.current = kind }
            .help(help)
            .accessibilityElement(children: .combine)
            .accessibilityValue(needsSorting ? "Needs sorting" : "")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct Footer: View {
    @ObservedObject var store: Store
    @ObservedObject var bus = Bus.shared

    var body: some View {
        HStack(spacing: 8) {
            status
            Spacer(minLength: 8)
            KeyButton(title: "New", help: "⌘N") { store.newItem() }
            KeyButton(title: "Search", help: "⌘F") { store.onSearch() }
            KeyButton(title: "Week", help: "⌘0") { store.onWeek() }
        }
        .padding(.leading, Layout.left)
        .padding(.trailing, Layout.right)
        .padding(.vertical, 24)
    }

    /// One line at most, and only when there is something to say.
    @ViewBuilder private var status: some View {
        if !bus.online {
            Text("Dodo's core isn't answering").meta(strong: true)
        } else if let s = store.status {
            Text(s).meta(strong: true).lineLimit(2)
        } else if let f = store.focus {
            Button { store.showFocusMenu() } label: { Text("Focus on \(f)").meta(strong: true).lineLimit(1) }
                .buttonStyle(.plain)
                .help("Show another tag, or turn focus off")
        } else if let p = store.pointed, p != store.projects.first, !p.outcome.isEmpty {
            Text(p.outcome).meta().lineLimit(1)
        } else if let hint = store.rankHint {
            Text(hint).meta().lineLimit(1)
        } else if !store.phoneLive, store.lastPull != nil {
            TimelineView(.periodic(from: .now, by: 20)) { _ in
                let m = store.minutesSincePull ?? 0
                Text(m < 1 ? "Phone checked now" : "Phone checked \(m) min ago").meta().lineLimit(1)
            }
        }
    }
}
