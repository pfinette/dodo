import AppKit
import SwiftUI

// Painted hardware parts. Each takes its colors from Theme, so both appearances follow the system.
// In the compact layout they drop their bezels, outlines and fills and become words on a flat ground.

/// A recessed screen. Content never sits on the bare faceplate.
struct ScreenBox<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        if Layout.compact {
            content.background(Color(Theme.screen)).clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            bezel
        }
    }

    private var bezel: some View {
        content
            .background(Color(Theme.screen))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Theme.screenEdge), lineWidth: 1))
            .overlay(alignment: .top) {
                if scheme == .light {
                    Rectangle().fill(Color.black.opacity(0.05)).frame(height: 1).padding(.horizontal, 5).padding(.top, 1)
                }
            }
    }
}

/// A small readout box. Put `Text` children inside and color the signal part yourself.
struct LCD<Content: View>: View {
    var height: CGFloat? = nil
    var minWidth: CGFloat? = nil
    private let content: Content
    init(height: CGFloat? = nil, minWidth: CGFloat? = nil, @ViewBuilder _ content: () -> Content) {
        self.height = height
        self.minWidth = minWidth
        self.content = content()
    }

    var body: some View {
        let compact = Layout.compact
        HStack(spacing: 6) { content }
            .font(.mono(11, .medium))
            .tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(Color(Theme.screenText))
            .lineLimit(1)
            .padding(.horizontal, compact ? 0 : 8)
            .padding(.vertical, height == nil ? 3 : 0)
            .frame(minWidth: compact ? nil : minWidth, minHeight: height, maxHeight: height, alignment: .trailing)
            .background(compact ? Color.clear : Color(Theme.lcdBg))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(compact ? Color.clear : Color(Theme.lcdEdge), lineWidth: 1))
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

/// A row of named positions. The selected one fills with groove.
struct PositionSwitch: View {
    let options: [String]
    let selected: Int
    var segmentWidth: CGFloat = 86
    let onSelect: (Int) -> Void

    var body: some View {
        if Layout.compact { words } else { segments }
    }

    /// The compact switch: its positions as words, the selected one in ink.
    private var words: some View {
        HStack(spacing: 16) {
            ForEach(options.indices, id: \.self) { i in
                Text(options[i])
                    .font(.din(11))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .foregroundStyle(Color(i == selected ? Theme.ink : Theme.dimLabel))
                    .frame(height: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(i) }
                    .accessibilityLabel(options[i])
                    .accessibilityAddTraits(i == selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                Text(options[i])
                    .font(.din(10))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .foregroundStyle(Color(Theme.ink))
                    .frame(width: segmentWidth, height: 24)
                    .background(i == selected ? Color(Theme.groove) : Color.clear)
                    .overlay(alignment: .leading) {
                        if i > 0 { Rectangle().fill(Color(Theme.ink)).frame(width: 1) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(i) }
                    .accessibilityLabel(options[i])
                    .accessibilityAddTraits(i == selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(Theme.ink), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/// An outlined button. `signal` fills it green (the PLAN button only).
struct HWButton: View {
    let title: String
    var signal = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(HWButtonStyle(signal: signal, enabled: enabled))
            .disabled(!enabled)
    }
}

struct HWButtonStyle: ButtonStyle {
    let signal: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        if Layout.compact {
            return AnyView(configuration.label
                .font(.din(11))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(signal ? Theme.accentText : (enabled ? Theme.ink : Theme.btnOffText)))
                .opacity(configuration.isPressed ? 0.5 : 1)
                .frame(minHeight: 24)
                .contentShape(Rectangle()))
        }
        let edge = signal ? Theme.accentFill : (enabled ? Theme.ink : Theme.btnOffEdge)
        let fill: Color = signal ? Color(Theme.accentFill) : (configuration.isPressed ? Color(Theme.groove) : .clear)
        return AnyView(configuration.label
            .font(.din(10))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Color(signal ? Theme.onAccent : (enabled ? Theme.ink : Theme.btnOffText)))
            .padding(.horizontal, 10)
            .frame(minWidth: 64, minHeight: 24, maxHeight: 24)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(edge), lineWidth: 1))
            .brightness(signal && configuration.isPressed ? -0.08 : 0))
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

/// A month calendar in an alert. Arrow keys move the day, Return sets it, Esc cancels.
@MainActor func pickDay(_ initial: Date) -> Date? {
    let picker = NSDatePicker()
    picker.datePickerStyle = .clockAndCalendar
    picker.datePickerElements = .yearMonthDay
    picker.dateValue = initial
    picker.sizeToFit()
    let alert = NSAlert()
    alert.messageText = "Pick a date"
    alert.accessoryView = picker
    alert.addButton(withTitle: "Set")
    alert.addButton(withTitle: "Cancel")
    alert.layout()
    alert.window.initialFirstResponder = picker
    return alert.runModal() == .alertFirstButtonReturn ? picker.dateValue : nil
}
