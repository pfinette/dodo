import AppKit
import SwiftUI

// The day as a radio scale (SPEC 3.16). Meetings are bars above the hours and the orange pointer is now.

struct DayStrip: View {
    nonisolated static let height: CGFloat = 58

    let agenda: Agenda
    /// Only the ticks, bars and pointer, for a column of the week.
    var compact = false

    // shortcut: the scale covers 8:00 to 18:00, widen it if early or evening meetings matter.
    private static let from = 8 * 60, to = 18 * 60

    var body: some View {
        // Every minute, so the pointer and the next meeting keep up.
        TimelineView(.everyMinute) { _ in
            // A past day is over, so all its meetings are grey.
            let now = agenda.date == Dates.today ? Dates.minute : agenda.date < Dates.today ? 24 * 60 : nil
            GeometryReader { g in
                let w = g.size.width
                let x = { (m: Int) in w * CGFloat(min(max(m, Self.from), Self.to) - Self.from) / CGFloat(Self.to - Self.from) }
                let pointer = now.flatMap { (Self.from...Self.to).contains($0) ? x($0) : nil }
                ZStack(alignment: .topLeading) {
                    ForEach(8...18, id: \.self) { h in
                        Color(Theme.mark).frame(width: 1, height: 5).offset(x: min(x(h * 60), w - 1), y: 35)
                        if h % 2 == 0, !compact {
                            Text("\(h)").meta().frame(width: 40, alignment: h == 8 ? .leading : h == 18 ? .trailing : .center)
                                .offset(x: h == 8 ? 0 : h == 18 ? w - 40 : x(h * 60) - 20, y: 44)
                        }
                    }
                    .accessibilityHidden(true)
                    ForEach(agenda.events.filter { $0.end > Self.from && $0.start < Self.to }, id: \.self) { e in
                        Button { Self.join(e) } label: {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Color(e.routine || e.end <= now ?? 0 ? Theme.mark : Theme.ink))
                                .frame(height: e.routine ? 3 : 8)
                                .frame(height: 20, alignment: .bottom)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(x(e.end) - x(e.start) - 1, 2))
                        .offset(x: x(e.start), y: 11)
                        .help("\(Self.clock(e.start))–\(Self.clock(e.end)) \(e.title)")
                        .accessibilityLabel("\(Self.clock(e.start)) to \(Self.clock(e.end)), \(e.title)")
                    }
                    if !compact, let now, let next = agenda.events.first(where: { !$0.routine && $0.end > now }) {
                        let label = "\(Self.clock(next.start)) \(next.title)"
                        let size = min(ceil((label as NSString).size(withAttributes: [.font: Theme.sans(12)]).width) + 1, w)
                        Button { Self.join(next) } label: { Text(label).font(.sans(12)).foregroundStyle(Color(Theme.ink)).lineLimit(1) }
                            .buttonStyle(.plain)
                            .frame(width: size, height: 16, alignment: .leading)
                            .offset(x: Self.labelX(start: x(next.start), size: size, width: w, pointer: pointer), y: 4)
                            .help(next.url == nil ? next.title : "Join the call")
                    }
                    if let pointer {
                        RoundedRectangle(cornerRadius: 1).fill(Color(Theme.now)).frame(width: 2, height: 30)
                            .offset(x: pointer - 1, y: 10).allowsHitTesting(false)
                    }
                }
                .offset(y: compact ? -10 : 0)
            }
            .frame(height: compact ? 30 : Self.height)
        }
    }

    /// Where the next meeting's name starts: over its bar, inside the scale and clear of the pointer.
    static func labelX(start: CGFloat, size: CGFloat, width: CGFloat, pointer: CGFloat?) -> CGFloat {
        var x = min(start, width - size)
        if let p = pointer, p > x - 6, p < x + size + 6 { x = p + 6 + size <= width ? p + 6 : p - 6 - size }
        return max(0, x)
    }

    /// Joins the meeting's call, if it has one.
    static func join(_ e: Agenda.Event) {
        if let url = e.url.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
    }

    static func clock(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }

    /// "3h 10", "4h" or "25m".
    static func span(_ m: Int) -> String {
        m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)"
    }

    /// "3h 20 open", for the line above the scale.
    static func openLabel(_ a: Agenda) -> String { a.open == 0 ? "No open time" : "\(span(a.open)) open" }
}

/// Today's scale on a field of the sidebar's tone, with the open time above it.
struct DayField: View {
    nonisolated static let height: CGFloat = 12 + 18 + 6 + DayStrip.height + 6 + 26

    let agenda: Agenda

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(DayStrip.openLabel(agenda)).font(.sans(13)).foregroundStyle(Color(Theme.soft)).frame(height: 18)
            DayStrip(agenda: agenda)
        }
        .padding(.horizontal, Layout.outset)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(Theme.side)))
        .padding(.leading, Layout.left - Layout.outset)
        .padding(.trailing, Layout.right - Layout.outset)
        .padding(.bottom, 26)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
