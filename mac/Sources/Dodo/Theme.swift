import AppKit
import SwiftUI

// Tokens from docs/plan.md §3.1: one typeface, warm greys and one orange.

enum Theme {
    static let body = dyn(0xF3F3F1, 0x2E2E2C)
    /// The sidebar, one step darker than the body.
    static let side = dyn(0xEBEBE7, 0x272725)
    /// Today's column in the week, the one light day.
    static let today = dyn(0xFBFBFA, 0x3A3A37)
    static let ink = dyn(0x222220, 0xDEDDD7)
    static let soft = dyn(0x62625E, 0xA6A59E)
    /// Rings, ticks and past meetings.
    static let mark = dyn(0xB4B4AE, 0x7E7D77)
    /// A switch's track.
    static let quiet = dyn(0xDADAD5, 0x484844)
    /// The selection and an opened todo or note.
    static let sel = dyn(0xE7E7E3, 0x393936)
    static let key = dyn(0xFFFFFF, 0x3E3E3B)
    /// A switch's selected position, lighter than its track in both themes.
    static let thumb = dyn(0xFFFFFF, 0x60605B)
    /// A button's face inside an opened todo or note.
    static let cardKey = dyn(0xF3F3F1, 0x3E3E3B)
    static let edge = dyn(0xDDDDD9, 0x4A4A46)
    /// Orange means now: the pointer on the day and the number of the step you are on.
    static let now = dyn(0xEC5B13, 0xF4793A)

    /// The system font, with digits of one width so times and counts line up.
    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    /// A color that follows the system appearance.
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { a in rgb(a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) }
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(_ ns: NSColor) { self.init(nsColor: ns) }
}

extension Font {
    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Font(Theme.sans(size, weight)) }
}

/// A plain one-line field. Its empty text is as dark as other quiet text, since the system's own is too pale.
struct PlainField: View {
    let hint: String
    @Binding var text: String

    var body: some View {
        TextField(hint, text: $text, prompt: Text("")).textFieldStyle(.plain).tint(Color(Theme.ink)).overlay(alignment: .leading) {
            if text.isEmpty {
                Text(hint).foregroundStyle(Color(Theme.soft)).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

extension Text {
    /// The small grey line for counts, tags and ages. `strong` sets it in bold ink, for late todos and errors.
    func meta(strong: Bool = false) -> Text {
        font(.sans(12, strong ? .semibold : .regular)).foregroundStyle(Color(strong ? Theme.ink : Theme.soft))
    }
}
