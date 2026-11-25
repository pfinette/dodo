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
struct WOPRApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("classicLayout") private var classic = false

    var body: some Scene {
        Window("WOPR", id: "main") {
            Group { if classic { MainWindow() } else { CompactWindow() } }
                .onChange(of: classic) { _, on in fitWindow(classic: on) }
        }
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
                    Toggle("Classic Layout", isOn: $classic).keyboardShortcut("l", modifiers: [.command, .option])
                    Divider()
                    ForEach(Array(ViewKind.builtins.enumerated()), id: \.offset) { i, kind in
                        Button(kind.title) { Store.shared.current = kind }
                            .keyboardShortcut(KeyEquivalent(Character(ViewKind.key(i))), modifiers: .command)
                    }
                }
            }
    }
}

/// Gives the main window its layout's default size, keeping the top-left corner in place.
@MainActor func fitWindow(classic: Bool) {
    guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) else { return }
    let size = classic ? NSSize(width: 1180, height: 700) : NSSize(width: 760, height: 560)
    let top = w.frame.maxY
    var frame = w.frameRect(forContentRect: NSRect(origin: .zero, size: size))
    frame.origin = NSPoint(x: w.frame.minX, y: top - frame.height)
    w.setFrame(frame, display: true, animate: false)
}
