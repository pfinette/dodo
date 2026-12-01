import AppKit
import SwiftUI

// Tokens from docs/plan.md §3.1. Paper in light mode, graphite in dark mode.

enum Theme {
    static let face = dyn(0xEFEEE9, 0x1F2023)
    static let groove = dyn(0xC4C0B6, 0x444442)
    static let ink = dyn(0x1B1B1A, 0xECEAE4)
    static let dimLabel = dyn(0x5C5953, 0x9A978F)
    static let screen = dyn(0xF8F8F5, 0x252629)
    static let screenEdge = dyn(0xABA79E, 0x0E0E0F)
    static let screenText = dyn(0x1C1C1B, 0xECEAE4)
    static let screenDim = dyn(0x66645F, 0xA3A4A8)
    static let unlit = dyn(0xE6E5E0, 0x3B3D42)
    static let accentFill = dyn(0x5CC566, 0x5FD068)
    static let accentText = dyn(0x2A7434, 0x5FD068)

    /// Accent at 20% over the screen. Done plan slots sit back so the next step leads.
    static let doneTint = dyn(0xD9EED8, 0x314836)
    static let overdueText = dyn(0xB5342B, 0xFF6B5B)
    static let overdueLamp = dyn(0xD9473A, 0xFF6B5B)
    static let segLit = dyn(0x77756F, 0x9A9DA3)
    static let screenFaint = dyn(0x7A7872, 0x8A8C92)
    static let rowLine = dyn(0xECEBE6, 0x323439)
    static let rowSel = dyn(0xEEEDE8, 0x34363B)
    static let rowHi = dyn(0xE6E5DF, 0x3C3F44)
    static let chipEdge = dyn(0xD6D4CE, 0x4A4D53)
    static let tagEdge = dyn(0xA9A7A1, 0x6A6D74)
    static let card = dyn(0xFFFFFF, 0x2C2E32)
    static let cardEdge = dyn(0xE0DED8, 0x3D4045)
    static let btnOffText = dyn(0x8F8B82, 0x444442)
    static let onAccent = rgb(0x1B1B1A)
    /// Keycaps: a face a step lighter than anything they sit on, and a hairline edge.
    static let keyFace = dyn(0xFFFFFF, 0x34363B)
    static let keyEdge = dyn(0xD3D0C8, 0x4A4D53)
    /// A switch's raised position, lighter than its track in both themes.
    static let thumb = dyn(0xFFFFFF, 0x55595F)

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    // Labels and the wordmark: DIN, uppercase, tracked. Data: SF Mono. Titles and prose: SF Pro.

    static func din(_ size: CGFloat) -> NSFont {
        NSFont(name: "DINAlternate-Bold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    /// A color that follows the system appearance. Dark mode is graphite, so it reads all day.
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in rgb(isDark(appearance) ? dark : light) }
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
    static func din(_ size: CGFloat) -> Font { Font(Theme.din(size)) }
    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Font(Theme.mono(size, weight)) }
}
