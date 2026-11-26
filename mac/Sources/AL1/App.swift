import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Dev aid: AL1_APPEARANCE=dark|light pins the appearance, for screenshots.
        switch ProcessInfo.processInfo.environment["AL1_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        // `swift run` has no bundle, so the Dock would show the generic icon. The installed app uses AL 1.icns.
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Ending editing commits the open card. Quit then waits up to 2 s for its write to land.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        NSApp.keyWindow?.makeFirstResponder(nil)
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
struct AL1App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("AL 1", id: "main") { MainWindow() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 760, height: 560)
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
                }
            }
    }
}
