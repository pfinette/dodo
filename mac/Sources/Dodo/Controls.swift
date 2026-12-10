import AppKit
import SwiftUI

// Hardware parts, drawn flat: no bezels, outlines or fills, just words on the ground.
// Each takes its colors from Theme, so both appearances follow the system.

/// A screen. Content never sits on the bare faceplate.
struct ScreenBox<Content: View>: View {
    private let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        content.background(Color(Theme.screen)).clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// A small readout. Put `Text` children inside and color the signal part yourself.
struct LCD<Content: View>: View {
    private let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        HStack(spacing: 6) { content }
            .font(.mono(11, .medium))
            .tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(Color(Theme.screenText))
            .lineLimit(1)
            .padding(.vertical, 3)
    }
}

/// The overdue lamp. It glows in dark mode only.
struct Lamp: View {
    @Environment(\.colorScheme) private var scheme
    var lit = true
    var body: some View {
        Circle()
            .fill(lit ? Color(Theme.overdueLamp) : Color(Theme.unlit))
            .frame(width: 7, height: 7)
            .shadow(color: lit && scheme == .dark ? Color(Theme.overdueLamp).opacity(0.55) : .clear, radius: 3)
    }
}

/// Printed label under a control, on one shared baseline.
struct Printed<Content: View>: View {
    let label: String
    private let content: Content
    init(_ label: String, @ViewBuilder _ content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 8) {
            content
            Text(label)
                .font(.din(10))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(Theme.dimLabel))
                .lineLimit(1)
                .frame(height: 14)
        }
    }
}

/// A switch with its positions printed on it. The selected position is a raised thumb.
struct PositionSwitch: View {
    let options: [String]
    let selected: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let on = i == selected
                Text(options[i])
                    .font(.din(10))
                    .tracking(1)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .foregroundStyle(Color(on ? Theme.ink : Theme.screenFaint))
                    .padding(.horizontal, 10)
                    .frame(height: 20)
                    .background(Capsule().fill(Color(on ? Theme.thumb : .clear)))
                    .overlay(Capsule().strokeBorder(Color(on ? Theme.keyEdge : .clear), lineWidth: 1))
                    .contentShape(Capsule())
                    .onTapGesture { onSelect(i) }
                    .accessibilityLabel(options[i])
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color(Theme.unlit)))
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// A key's legend on a keycap. A lit key fills with the accent; only the main action on a screen is lit.
    func keyCap(signal: Bool = false, enabled: Bool = true, pressed: Bool = false) -> some View {
        let lit = signal && enabled
        return self
            .font(.din(11))
            .tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(Color(lit ? Theme.onAccent : enabled ? Theme.ink : Theme.screenFaint))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(Color(lit ? Theme.accentFill : Theme.keyFace)))
            .overlay(Capsule().strokeBorder(Color(lit ? .clear : Theme.keyEdge), lineWidth: 1))
            .opacity(pressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

/// A key. `signal` lights it green (Plan, Commit, Set).
struct HWButton: View {
    let title: String
    var signal = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(HWButtonStyle(signal: signal, enabled: enabled))
            .disabled(!enabled)
            // Keys go through each window's shortcuts, so buttons never take focus or draw the system ring.
            .focusable(false)
    }
}

struct HWButtonStyle: ButtonStyle {
    let signal: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.keyCap(signal: signal, enabled: enabled, pressed: configuration.isPressed)
    }
}

/// A tag's shortcut letter in a small box (3.622).
struct TagLetterBox: View {
    let letter: String
    var body: some View {
        Text(letter.uppercased())
            .font(.mono(9, .semibold))
            .foregroundStyle(Color(Theme.screenDim))
            .frame(width: 14, height: 14)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color(Theme.tagEdge), lineWidth: 1))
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
                Text(Self.monthTitle.string(from: day)).font(.system(size: 15, weight: .bold)).foregroundStyle(Color(Theme.screenText))
                Spacer()
                Button { shift(.month, -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(HWButtonStyle(signal: false, enabled: true)).help("Previous month")
                Button { shift(.month, 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(HWButtonStyle(signal: false, enabled: true)).help("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: 7), spacing: 2) {
                // Keyed by position: T and S repeat.
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, w in
                    Text(w).font(.din(10)).tracking(1).foregroundStyle(Color(Theme.dimLabel)).frame(height: 20)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d { cell(d) } else { Color.clear.frame(height: 28) }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                HWButton(title: "Cancel") { done(nil) }
                HWButton(title: "Set", signal: true) { done(day) }
            }
        }
        .padding(18)
        .fixedSize()
        .background(Color(Theme.screen))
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

    /// The picked day is lit like a key. Today wears a ring.
    private func cell(_ d: Date) -> some View {
        let picked = cal.isDate(d, inSameDayAs: day)
        return Text("\(cal.component(.day, from: d))")
            .font(.mono(12, picked ? .semibold : .regular))
            .foregroundStyle(Color(picked ? Theme.onAccent : Theme.ink))
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color(picked ? Theme.accentFill : .clear)))
            .overlay(Circle().strokeBorder(Color(cal.isDateInToday(d) && !picked ? Theme.keyEdge : .clear), lineWidth: 1))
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
