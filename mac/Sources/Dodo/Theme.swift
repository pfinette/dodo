import AppKit
import SwiftUI

// Tokens from docs/plan.md §3.1: one typeface, warm greys, a red pointer and a yellow highlighter.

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
    /// The selection on a `side` field, where `sel` would barely show in light mode.
    static let sideSel = dyn(0xDDDDD8, 0x393936)
    static let key = dyn(0xFFFFFF, 0x3E3E3B)
    /// A switch's selected position, lighter than its track in both themes.
    static let thumb = dyn(0xFFFFFF, 0x60605B)
    /// A button's face inside an opened todo or note.
    static let cardKey = dyn(0xF3F3F1, 0x3E3E3B)
    static let edge = dyn(0xDDDDD9, 0x4A4A46)
    /// The pointer on the day scale, a radio dial's red needle. It reads on the grey and across an ink bar.
    static let now = dyn(0xE0301E, 0xFF5A45)
    /// The highlighter ink behind the step you are on. It is translucent, so overlaps darken like real ink.
    /// Light mode lays it on thin, like a real pen on paper. Yellow only reads as yellow on dark grey when it
    /// is bright, so dark mode lays a softer yellow on thick and sets the title in `onMarker`.
    static let marker = dyn(0xFFDD33, 0xF5DA6A, alpha: 0.45, 0.76)
    /// The ink that pools where the pen lands and lifts, laid over `marker`. Dark mode keeps it thin, or the
    /// pools stack near opaque and read as hard caps.
    static let pool = dyn(0xFFDD33, 0xF5DA6A, alpha: 0.45, 0.22)
    /// A title over the highlighter, dark in both themes.
    static let onMarker = dyn(0x222220, 0x222220)

    /// Akkurat is a paid font, so the repo can't carry it. Macs without it get the system font.
    static let akkurat = ["Akkurat-Regular", "Akkurat-Bold"].allSatisfy { NSFont(name: $0, size: 12) != nil }

    /// Both fonts have digits of one width, so times and counts line up.
    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        (akkurat ? NSFont(name: weight == .regular ? "Akkurat-Regular" : "Akkurat-Bold", size: size) : nil)
            ?? .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    /// gyshido.com's typeface, for the GYSHIDO page. It is a paid font too, so this is nil without it.
    static func brutal(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont? {
        NSFont(name: weight == .regular ? "BrutalType" : weight == .medium ? "BrutalType-Medium" : "BrutalType-ExtraBold", size: size)
    }

    /// Letter spacing for Akkurat's headlines. The system font tightens itself, and a kern of 0 would stop that.
    static func kern(_ size: CGFloat) -> CGFloat? { akkurat && size > 16 ? -size * 0.018 : nil }

    /// A color that follows the system appearance.
    static func dyn(_ light: UInt32, _ dark: UInt32, alpha la: CGFloat = 1, _ da: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { a in
            a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark, da) : rgb(light, la)
        }
    }

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension Color {
    init(_ ns: NSColor) { self.init(nsColor: ns) }
}

/// A font for SwiftUI text. Akkurat sits high in its line box, so `drop` lowers it to center its capitals.
struct Sans {
    let font: Font, drop: CGFloat, kern: CGFloat?

    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Sans {
        Sans(font: Font(Theme.sans(size, weight)), drop: Theme.akkurat ? size * 0.2 : 0, kern: Theme.kern(size))
    }

    static func brutal(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Sans {
        Theme.brutal(size, weight).map { Sans(font: Font($0), drop: 0, kern: nil) } ?? .sans(size, weight)
    }
}

extension Text {
    /// The lower baseline also makes Akkurat's lines as tall as the system font's.
    func font(_ s: Sans) -> Text { s.drop == 0 ? font(s.font) : font(s.font).baselineOffset(-s.drop).kerning(s.kern ?? 0) }
}

extension View {
    /// For fields, which ignore a baseline offset.
    func font(_ s: Sans) -> some View { font(s.font).offset(y: s.drop / 2) }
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
    /// The small grey line for counts, tags and ages. `strong` sets it in bold ink, for errors. `late` only darkens it.
    func meta(strong: Bool = false, late: Bool = false) -> Text {
        font(.sans(12, strong ? .semibold : .regular)).foregroundStyle(Color(strong || late ? Theme.ink : Theme.soft))
    }
}
