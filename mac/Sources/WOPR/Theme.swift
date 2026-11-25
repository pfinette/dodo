import AppKit
import SwiftUI

// Tokens from docs/plan.md §3.1. Paper in light mode, the backlit screen in dark mode.

enum Theme {
    static let face = dyn(0xDCD9D1, 0x2B2B2A, compact: 0x1F2023, compactLight: 0xEFEEE9)
    static let groove = dyn(0xC4C0B6, 0x444442)
    static let ink = dyn(0x1B1B1A, 0xECEAE4)
    static let dimLabel = dyn(0x5C5953, 0x9A978F)
    static let screen = dyn(0xF8F8F5, 0x17181A, compact: 0x252629)
    static let sidebar = dyn(0xEFEEE9, 0x1F2023)  // the compact face
    static let screenEdge = dyn(0xABA79E, 0x0E0E0F)
    static let screenText = dyn(0x1C1C1B, 0xE6E4DE, compact: 0xECEAE4)
    static let screenDim = dyn(0x66645F, 0x828488, compact: 0xA3A4A8)
    static let unlit = dyn(0xE6E5E0, 0x2C2E32, compact: 0x3B3D42)
    static let accentFill = dyn(0x5CC566, 0x5FD068)
    static let accentText = dyn(0x2A7434, 0x5FD068)
    static let overdueText = dyn(0xB5342B, 0xFF6B5B)
    static let overdueLamp = dyn(0xD9473A, 0xFF6B5B)
    static let segLit = dyn(0x77756F, 0x9A9DA3)
    static let screenFaint = dyn(0xB1AFA9, 0x5A5D63, compact: 0x8A8C92, compactLight: 0x7A7872)
    static let rowLine = dyn(0xECEBE6, 0x222428, compact: 0x323439)
    static let rowSel = dyn(0xEEEDE8, 0x24262A, compact: 0x34363B)
    static let rowHi = dyn(0xE6E5DF, 0x2A2D33, compact: 0x3C3F44)
    static let chipEdge = dyn(0xD6D4CE, 0x3A3D43, compact: 0x4A4D53)
    static let tagEdge = dyn(0xA9A7A1, 0x55585E, compact: 0x6A6D74)
    static let card = dyn(0xFFFFFF, 0x1F2124, compact: 0x2C2E32)
    static let cardEdge = dyn(0xE0DED8, 0x2E3136, compact: 0x3D4045)
    static let lcdBg = dyn(0xF4F4F0, 0x17181A)
    static let lcdEdge = dyn(0xA5A198, 0x0E0E0F)
    static let btnOffEdge = dyn(0xA9A59B, 0x444442)
    static let btnOffText = dyn(0x8F8B82, 0x444442)
    static let onAccent = rgb(0x1B1B1A)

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

    /// `compact` and `compactLight` are the compact layout's values. Its dark mode is graphite instead
    /// of the backlit screen, so it reads all day.
    private static func dyn(_ light: UInt32, _ dark: UInt32, compact: UInt32? = nil, compactLight: UInt32? = nil) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let alt = Layout.compact ? (isDark ? compact : compactLight) : nil
            return rgb(alt ?? (isDark ? dark : light))
        }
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
