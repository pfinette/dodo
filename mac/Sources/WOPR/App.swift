import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Dev aid: WOPR_APPEARANCE=dark|light pins the appearance, for screenshots.
        switch ProcessInfo.processInfo.environment["WOPR_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        // `swift run` has no bundle, so the Dock would show the generic icon. The installed app uses WOPR.icns.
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
}

@main
struct WOPRApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("WOPR", id: "main") { MainWindow() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1180, height: 700)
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
                            .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                    }
                }
            }
    }
}
