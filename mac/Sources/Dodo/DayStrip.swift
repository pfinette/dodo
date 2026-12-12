import AppKit
import SwiftUI

// The day's meetings as one bar with its open time (SPEC 3.16). Today and planning both show it.

struct DayStrip: View {
    nonisolated static let height: CGFloat = 74

    let agenda: Agenda
    /// Planning shows the open time alone. Today names the meeting that is on or next.
    var planning = false

    // shortcut: the bar covers 8:00 to 18:00, widen it if early or evening meetings matter.
    private static let from = 8 * 60, to = 18 * 60

    var body: some View {
        // Every minute, so the now line and the next meeting keep up.
        TimelineView(.everyMinute) { _ in
            let now = agenda.date == Dates.today ? Dates.minute : nil
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    let open = agenda.open == 0 ? "No open time" : "\(Self.span(agenda.open)) open"
                    if planning {
                        word(open, Theme.screenText)
                        Spacer()
                        if agenda.longest < agenda.open { word("Longest \(Self.span(agenda.longest))", Theme.screenDim) }
                    } else {
                        if let next = agenda.events.first(where: { !$0.routine && $0.end > now ?? 0 }) { meeting(next) }
                        Spacer()
                        word(open, Theme.screenText)
                    }
                }
                .frame(height: 18)
                GeometryReader { g in
                    let x = { (m: Int) in g.size.width * CGFloat(min(max(m, Self.from), Self.to) - Self.from) / CGFloat(Self.to - Self.from) }
                    ZStack(alignment: .leading) {
                        Color(Theme.unlit)
                        ForEach(agenda.events.filter { $0.end > Self.from && $0.start < Self.to }, id: \.self) { e in
                            Button { open(e) } label: {
                                if e.routine { Hatch().stroke(Color(Theme.stripBlock), lineWidth: 1) } else { Color(Theme.stripBlock) }
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .frame(width: max(x(e.end) - x(e.start) - 1, 2))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .offset(x: x(e.start))
                            .help("\(Self.clock(e.start))–\(Self.clock(e.end)) \(e.title)")
                            .accessibilityLabel("\(Self.clock(e.start)) to \(Self.clock(e.end)), \(e.title)")
                        }
                        if let now, (Self.from...Self.to).contains(now) {
                            Color(Theme.screenText).frame(width: 2).offset(x: x(now) - 1).allowsHitTesting(false)
                        }
                    }
                }
                .frame(height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                HStack(spacing: 0) {
                    ForEach(Array(stride(from: 8, through: 18, by: 2)), id: \.self) { h in
                        if h > 8 { Spacer(minLength: 0) }
                        Text("\(h)").font(.mono(10)).foregroundStyle(Color(Theme.screenFaint))
                    }
                }
                .frame(height: 12)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(height: Self.height, alignment: .top)
        }
    }

    private func word(_ s: String, _ color: NSColor) -> some View {
        Text(s).font(.mono(11, .medium)).tracking(0.6).textCase(.uppercase).foregroundStyle(Color(color)).lineLimit(1).fixedSize()
    }

    private func meeting(_ e: Agenda.Event) -> some View {
        Button { open(e) } label: {
            HStack(spacing: 8) {
                Text(Self.clock(e.start)).font(.mono(12)).foregroundStyle(Color(Theme.screenDim))
                Text(e.title).font(.system(size: 13)).foregroundStyle(Color(Theme.screenText)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(e.url == nil ? e.title : "Join the call")
    }

    /// Joins the meeting's call, if it has one.
    private func open(_ e: Agenda.Event) {
        if let url = e.url.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
    }

    static func clock(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }

    /// "3h 10", "4h" or "25m".
    static func span(_ m: Int) -> String {
        m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)"
    }
}

/// Diagonal lines, for routine blocks such as lunch.
private struct Hatch: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            for x in stride(from: r.minX - r.height, to: r.maxX, by: 5) {
                p.move(to: CGPoint(x: x, y: r.maxY))
                p.addLine(to: CGPoint(x: x + r.height, y: r.minY))
            }
        }
    }
}
