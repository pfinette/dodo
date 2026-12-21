import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Opens the main window, or brings it forward. MainWindow sets it once it appears.
    @MainActor static var openMain: () -> Void = {}

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Dev aid: DODO_APPEARANCE=dark|light pins the appearance, for screenshots.
        switch ProcessInfo.processInfo.environment["DODO_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        // `swift run` has no bundle, so the Dock would show the generic icon. The installed app uses Dodo.icns.
        if Bundle.main.bundleIdentifier == nil {
            let png = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../assets/icon.png")
            NSApp.applicationIconImage = NSImage(contentsOf: png.standardized)
        }
        QuickEntry.shared.install()
        Store.shared.onNewTodo = { QuickEntry.shared.show() }
        PlanSession.shared.install()
        Palette.shared.install()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The app outlives its window, so the quick-entry hotkey and the phone pull keep running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A Dock click brings the window back after it was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.openMain()
        return true
    }

    /// Ending editing commits the open card. Quit then waits up to 2 s for its write to land.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        QuickEntry.shared.flush()
        NSApp.windows.forEach { $0.makeFirstResponder(nil) }
        Task { @MainActor in
            // The commit starts on SwiftUI's next turn, so give it a moment before checking.
            try? await Task.sleep(nanoseconds: 200_000_000)
            let deadline = Date().addingTimeInterval(2)
            while Bus.shared.busy && Date() < deadline { try? await Task.sleep(nanoseconds: 50_000_000) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct DodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    /// A write to a core that just exited would otherwise kill the app. Bus catches the error instead.
    init() { signal(SIGPIPE, SIG_IGN) }

    var body: some Scene {
        Window("Dodo", id: "main") { MainWindow() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 800, height: 668)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New") { Store.shared.newItem() }.keyboardShortcut("n")
                }
                CommandGroup(after: .textEditing) {
                    Button("Search") { Store.shared.onSearch() }.keyboardShortcut("f")
                    Button("Command Palette") { Palette.shared.show() }.keyboardShortcut("p")
                    Button("Plan Tomorrow") { Store.shared.onPlan() }.keyboardShortcut("i", modifiers: [.command, .shift])
                }
                CommandGroup(replacing: .help) {
                    Button("Keyboard Shortcuts") { Store.shared.showKeys.toggle() }.keyboardShortcut("/")
                }
                CommandGroup(after: .sidebar) {
                    ForEach(Array(ViewKind.builtins.enumerated()), id: \.offset) { i, kind in
                        Button(kind.title) { Store.shared.current = kind }
                            .keyboardShortcut(KeyEquivalent(Character(ViewKind.key(i))), modifiers: .command)
                    }
                    Button("Week") { Store.shared.onWeek() }.keyboardShortcut("0")
                    Button("Projects") { Store.shared.onProjects() }.keyboardShortcut("j")
                }
            }

        Window("Week", id: "week") { WeekView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1200, height: 720)
            .restorationBehavior(.disabled)

        Window("Projects", id: "projects") { ProjectsView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1240, height: 840)
            .restorationBehavior(.disabled)

        Window("Keyboard Shortcuts", id: "keys") { KeysSheet(store: Store.shared) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
    }
}
