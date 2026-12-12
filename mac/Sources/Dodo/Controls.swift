import AppKit
import SwiftUI

// Controls every window shares. Colors come from Theme, so both appearances follow the system.

/// A switch with its positions written on it. The selected one sits on a raised key.
struct PositionSwitch: View {
    let options: [String]
    let selected: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let on = i == selected
                Text(options[i])
                    .font(.sans(13))
                    .lineLimit(1)
                    .foregroundStyle(Color(Theme.ink))
                    .padding(.horizontal, 12)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(on ? Theme.thumb : .clear)))
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(i) }
                    .accessibilityLabel(options[i])
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(Theme.quiet)))
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

/// A button. `card` gives it the face that shows on an opened todo or note.
struct KeyButton: View {
    let title: String
    var help = ""
    var enabled = true
    var card = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(KeyStyle(enabled: enabled, card: card))
            .disabled(!enabled)
            // Keys go through each window's shortcuts, so buttons never take focus or draw the system ring.
            .focusable(false)
            .help(help)
    }
}

struct KeyStyle: ButtonStyle {
    var enabled = true
    var card = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sans(13))
            .lineLimit(1)
            .foregroundStyle(Color(enabled ? Theme.ink : Theme.soft))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(card ? Theme.cardKey : Theme.key)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Theme.edge), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
            .fixedSize()
    }
}

/// A todo's ring, 13 pt wide. A waiting todo's is dashed, since the next move is someone else's.
struct Ring: View {
    var waiting = false
    var body: some View {
        Circle().inset(by: 0.5)
            .stroke(Color(Theme.mark), style: StrokeStyle(lineWidth: 1, dash: waiting ? [2.5, 2] : []))
            .frame(width: 13, height: 13)
    }
}

/// Closure-backed NSMenu for pop-ups.
@MainActor
final class PopMenu: NSObject {
    private var actions: [() -> Void] = []

    /// Items are `(title, action)`. A `nil` entry is a separator.
    func show(_ items: [(String, () -> Void)?], at point: NSPoint? = nil, in view: NSView? = nil) {
        actions = []
        let menu = NSMenu()
        for item in items {
            guard let (title, action) = item else { menu.addItem(.separator()); continue }
            let mi = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = actions.count
            actions.append(action)
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: point ?? NSEvent.mouseLocation, in: point == nil ? nil : view)
    }

    @objc private func fire(_ sender: NSMenuItem) { actions[sender.tag]() }
}

/// A month calendar in a small modal panel. Arrow keys move the day, Return sets it, Esc cancels.
/// It replaces NSDatePicker in an alert, whose system-blue day and buttons broke the flat form.
/// The panel opens on the next run-loop turn. Opened inside a menu or button action, it ignores mouse clicks.
@MainActor func pickDay(_ initial: Date, then set: @escaping (Date) -> Void) {
    DispatchQueue.main.async { if let day = runDayPicker(initial) { set(day) } }
}

@MainActor private func runDayPicker(_ initial: Date) -> Date? {
    var result: Date?
    let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    panel.titlebarAppearsTransparent = true
    panel.titleVisibility = .hidden
    panel.isMovableByWindowBackground = true
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(b)?.isHidden = true }
    let host = NSHostingView(rootView: DayPicker(initial: initial) { picked in
        result = picked
        NSApp.stopModal()
    })
    panel.contentView = host
    panel.setContentSize(host.fittingSize)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    NSApp.runModal(for: panel)
    panel.orderOut(nil)
    return result
}

private struct DayPicker: View {
    let done: (Date?) -> Void
    @State private var day: Date
    @FocusState private var focused: Bool
    private let cal = Calendar.current

    init(initial: Date, done: @escaping (Date?) -> Void) {
        self.done = done
        _day = State(initialValue: Calendar.current.startOfDay(for: initial))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(Self.monthTitle.string(from: day)).font(.sans(15, .semibold)).foregroundStyle(Color(Theme.ink))
                Spacer()
                Button { shift(.month, -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(KeyStyle()).help("Previous month")
                Button { shift(.month, 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(KeyStyle()).help("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: 7), spacing: 2) {
                // Keyed by position: T and S repeat.
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, w in
                    Text(w).meta().frame(height: 20)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d { cell(d) } else { Color.clear.frame(height: 28) }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                KeyButton(title: "Cancel") { done(nil) }
                KeyButton(title: "Set") { done(day) }
            }
        }
        .padding(18)
        .fixedSize()
        .background(Color(Theme.body))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { shift(.day, -1); return .handled }
        .onKeyPress(.rightArrow) { shift(.day, 1); return .handled }
        .onKeyPress(.upArrow) { shift(.day, -7); return .handled }
        .onKeyPress(.downArrow) { shift(.day, 7); return .handled }
        .onKeyPress(.return) { done(day); return .handled }
        .onKeyPress(.escape) { done(nil); return .handled }
    }

    /// The picked day is filled. Today wears a ring.
    private func cell(_ d: Date) -> some View {
        let picked = cal.isDate(d, inSameDayAs: day)
        return Text("\(cal.component(.day, from: d))")
            .font(.sans(13, picked ? .semibold : .regular))
            .foregroundStyle(Color(picked ? Theme.body : Theme.ink))
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color(picked ? Theme.ink : .clear)))
            .overlay(Circle().strokeBorder(Color(cal.isDateInToday(d) && !picked ? Theme.mark : .clear), lineWidth: 1))
            .contentShape(Circle())
            .onTapGesture(count: 2) { done(d) }
            .onTapGesture { day = d }
            .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private func shift(_ unit: Calendar.Component, _ n: Int) {
        if let d = cal.date(byAdding: unit, value: n, to: day) { day = d }
    }

    /// Weekday initials, starting on the user's first weekday.
    private var weekdays: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let f = cal.firstWeekday - 1
        return Array(s[f...] + s[..<f])
    }

    /// The month's days, with blanks before the first so it lands under its weekday.
    private var cells: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: day),
              let first = cal.date(from: cal.dateComponents([.year, .month], from: day)) else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: first) }
    }

    private static let monthTitle: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f
    }()
}
