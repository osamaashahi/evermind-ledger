import SwiftUI
import UIKit

extension DaybookPeriod {
    var unitName: String {
        switch self {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        }
    }

    static func weekRange(_ first: String, _ last: String) -> String {
        guard let from = PurchaseDay.date(first), let to = PurchaseDay.date(last) else {
            return "\(first) – \(last)"
        }
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = "yMMMd"
        return formatter.string(from: from, to: to)
    }

    func title(for window: Window, today: String) -> String {
        guard let date = PurchaseDay.date(window.first) else { return window.first }
        switch self {
        case .daily:
            let style = Date.FormatStyle().weekday(.wide).month(.abbreviated).day()
            return window.first.prefix(4) == today.prefix(4) ? date.formatted(style) : date.formatted(style.year())
        case .weekly:
            return Self.weekRange(window.first, window.last)
        case .monthly:
            return date.formatted(.dateTime.month(.wide).year())
        case .yearly:
            let year = String(window.first.prefix(4))
            if window.last > today, let now = PurchaseDay.date(today) {
                return year + " · through " + now.formatted(.dateTime.month(.abbreviated).day())
            }
            return year
        }
    }
}

extension DaybookRidge.Point {
    func caption(for period: DaybookPeriod) -> String {
        guard let date = PurchaseDay.date(key) else { return key }
        switch period {
        case .daily, .monthly: return date.formatted(.dateTime.month(.abbreviated).day())
        case .weekly: return DaybookPeriod.weekRange(key, end)
        case .yearly: return date.formatted(.dateTime.month(.wide))
        }
    }

    var valueLabel: String {
        guard let totals = group.totals else { return "Unavailable" }
        if totals.isEmpty { return group.pending > 0 ? "Pending" : "0" }
        return totals.sorted { $0.key.code < $1.key.code }
            .map { "\($0.key.journalAmount($0.value)) \($0.key.code)" }.joined(separator: " · ")
    }
}

/// The amount above the chart always belongs to the whole selected period.
/// Scrubbing previews a point, without reassigning the draft or changing rows.
struct RidgeTimeline: View {
    let period: DaybookPeriod
    let ridge: DaybookRidge
    let selected: String
    let today: String
    let active: Int
    let phase: LunarPhase
    @Binding var preview: Int?
    let choose: (DaybookRidge.Point) -> Void
    let move: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @GestureState private var dragging = false
    @State private var isHorizontal: Bool?

    private var points: [DaybookRidge.Point] { ridge.points }

    private var shortPeriod: Bool { period == .daily || period == .weekly }
    private var selectionColor: Color { scheme == .dark ? .daybookInk : .journalAccent }

    var body: some View {
        VStack(spacing: 0) {
            chart
            if period == .daily {
                DayAxis(selected: selected, today: today, select: move) {
                    labels(Array(points.indices))
                }
            } else if period == .weekly {
                labels(Array(points.indices))
                    .modifier(DaySwipe { delta in
                        let forward = direction == .rightToLeft ? delta > 0 : delta < 0
                        if let key = period.adjacent(to: selected, forward: forward, today: today) { move(key) }
                    })
            } else if period == .monthly {
                monthTicks
            } else {
                labels(Array(points.indices))
            }
        }
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: active)
    }

    private var chart: some View {
        let point = points[active]
        // Reverse samples, not the artwork, so the lit side matches the Sundial.
        let rtl = direction == .rightToLeft
        let values = rtl ? Array(ridge.fractions.reversed()) : ridge.fractions
        return GeometryReader { proxy in
            ZStack {
                AlpineRidge(fractions: values, active: rtl ? points.count - 1 - active : active, phase: phase)
                scrubArea(proxy)
                if preview != nil {
                    let index = rtl ? points.count - 1 - active : active
                    let profile = AlpineProfile(fractions: values, width: proxy.size.width)
                    if let pin = profile.samples[index] {
                        readout(point, pin: pin, width: proxy.size.width)
                    }
                }
            }
        }
        .frame(height: 86)
        .padding(.top, 20)
        .padding(.horizontal, -AlpineProfile.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("daybookRidge")
        .accessibilityLabel("Spending by \(period == .yearly ? "month" : period == .weekly ? "week" : "day")")
        .accessibilityValue("\(point.caption(for: period)), \(point.valueLabel)")
        .accessibilityAdjustableAction { change in
            let next = active + (change == .increment ? 1 : -1)
            if points.indices.contains(next), !points[next].future { preview = next }
        }
        .accessibilityAction { choose(point) }
        .accessibilityAction(.escape) { preview = nil }
        .accessibilityHint("Adjust to explore, then double tap to open.")
    }

    private func readout(_ point: DaybookRidge.Point, pin: CGPoint, width: CGFloat) -> some View {
        let labelWidth = min(width - 8, (point.group.totals?.count ?? 0) > 1 ? 240 : 144)
        let center = min(width - labelWidth / 2 - 4, max(labelWidth / 2 + 4, pin.x))
        // SwiftUI mirrors positioning in RTL. The profile already uses physical coordinates.
        return Text(verbatim: point.valueLabel)
            .font(.journal(.subheadline)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.55)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.thinMaterial, in: Capsule())
            .frame(width: labelWidth)
            .position(x: direction == .rightToLeft ? width - center : center, y: pin.y - 26)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transaction { $0.animation = nil }
    }

    @ViewBuilder private func scrubArea(_ proxy: GeometryProxy) -> some View {
        let width = proxy.size.width
        let area = Color.clear.contentShape(Rectangle())
            .onTapGesture { location in track(x: location.x, width: width, final: true, tap: true) }
        if #available(iOS 18, *) {
            area.gesture(HorizontalJournalPan { pan in
                switch pan.state {
                case .began, .changed, .ended:
                    let x = pan.location(in: nil).x - proxy.frame(in: .global).minX
                    track(x: x, width: width, final: pan.state == .ended)
                default: preview = nil
                }
            })
        } else {
            area.simultaneousGesture(DragGesture(minimumDistance: 8)
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { value in
                    if isHorizontal == nil {
                        isHorizontal = abs(value.translation.width) > abs(value.translation.height) * 1.5
                    }
                    if isHorizontal == true { track(x: value.location.x, width: width, final: false) }
                }
                .onEnded { value in
                    if isHorizontal == true { track(x: value.location.x, width: width, final: true) }
                    isHorizontal = nil
                })
                .onChange(of: dragging) { if !dragging { isHorizontal = nil; preview = nil } }
        }
    }

    private func track(x: CGFloat, width: CGFloat, final: Bool, tap: Bool = false) {
        let offset = (direction == .rightToLeft ? width - x : x) - AlpineProfile.inset
        let span = max(1, width - 2 * AlpineProfile.inset)
        let i = min(points.count - 1, max(0, Int(offset / span * CGFloat(points.count))))
        guard points.indices.contains(i), !points[i].future else {
            preview = nil
            return
        }
        if final {
            preview = nil
            if tap || shortPeriod { choose(points[i]) }
        } else if preview != i { preview = i }
    }

    private func labels(_ indices: [Int]) -> some View {
        HStack(spacing: 0) {
            ForEach(indices, id: \.self) { i in
                axisButton(i).frame(maxWidth: .infinity)
            }
        }
        .contentShape(Rectangle())
    }

    // Only label a handful of days on dense monthly charts. Include the
    // inspected date and keep each label directly under its sample.
    private var monthTicks: some View {
        let last = points.count - 1
        var ticks = (0...5).map { Int((Double(last * $0) / 5).rounded()) }
        ticks.removeAll { abs($0 - active) < 4 }
        ticks.append(active)
        return GeometryReader { proxy in
            let step = proxy.size.width / CGFloat(points.count)
            ForEach(ticks.sorted(), id: \.self) { i in
                let index = direction == .rightToLeft ? last - i : i
                axisButton(i)
                    .frame(width: min(44, step * 4))
                    .position(x: step * (CGFloat(index) + 0.5), y: 22)
            }
        }
        .frame(height: 44)
    }

    private func axisButton(_ i: Int) -> some View {
        let point = points[i]
        let marked = i == active
        let tint = marked ? selectionColor : Color.journalBody
        return Button { choose(point) } label: {
            VStack(spacing: 2) {
                if let date = PurchaseDay.date(point.key) { axisText(point, date: date) }
                Capsule().fill(selectionColor)
                    .frame(width: period == .weekly ? 32 : 15, height: 2).opacity(marked ? 1 : 0)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .lineLimit(1).minimumScaleFactor(0.66)
            .monospacedDigit()
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: shortPeriod ? 48 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(point.future).opacity(point.future ? 0.5 : 1)
        .accessibilityIdentifier(period == .daily ? "day-\(point.key)" : "periodCell-\(point.key)")
        .accessibilityLabel(point.caption(for: period))
        .accessibilityValue(point.future ? "Future" : "\(point.valueLabel), \(point.group.pending) pending")
        .accessibilityAddTraits(marked ? .isSelected : [])
    }

    @ViewBuilder private func axisText(_ point: DaybookRidge.Point, date: Date) -> some View {
        let month = date.formatted(.dateTime.month(.abbreviated))
        let day = date.formatted(.dateTime.day())
        switch period {
        case .daily:
            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.journalMeta(.caption2)).textCase(.uppercase)
            Text(day).font(.journal(.callout))
        case .weekly:
            if let end = PurchaseDay.date(point.end) {
                let lastDay = end.formatted(.dateTime.day())
                if point.key.prefix(7) == point.end.prefix(7) {
                    Text(month).font(.journalMeta(.caption2)).textCase(.uppercase)
                    Text(day + "–" + lastDay).font(.journal(.callout))
                } else {
                    Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.journal(.footnote))
                    Text("– " + end.formatted(.dateTime.month(.abbreviated).day())).font(.journal(.footnote))
                }
            }
        case .monthly: Text(day).font(.journalMeta(.caption2))
        case .yearly: Text(month).font(.journalMeta(.caption2)).textCase(.uppercase)
        }
    }
}


/// Preserve the existing incremental date scrub on the weekday labels.
private struct DayAxis<Content: View>: View {
    let selected: String
    let today: String
    let select: (String) -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.layoutDirection) private var direction
    @State private var dial = WeekdayDial()
    @State private var tick = 0
    @GestureState private var dragging = false
    @State private var horizontal: Bool?

    var body: some View {
        interactiveStrip
            .sensoryFeedback(.selection, trigger: tick)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("weekdayDial")
    }

    @ViewBuilder private var interactiveStrip: some View {
        if #available(iOS 18.0, *) {
            content().gesture(HorizontalJournalPan { pan in
                switch pan.state {
                case .began, .changed, .ended:
                    scrub(pan.translation(in: pan.view).x, began: pan.state == .began)
                default: break
                }
            })
        } else {
            // Share the iOS 17 list's vertical drag. Lock axis once per touch.
            content().simultaneousGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { value in
                    let first = horizontal == nil
                    let delta = value.translation
                    if first { horizontal = abs(delta.width) > abs(delta.height) * 2 }
                    if horizontal == true { scrub(delta.width, began: first) }
                }
                .onEnded { value in
                    if horizontal == true { scrub(value.translation.width, began: false) }
                    horizontal = nil
                })
                .onChange(of: dragging) { if !dragging { horizontal = nil } }
        }
    }

    private func scrub(_ x: CGFloat, began: Bool) {
        var updated = dial
        if began { updated.begin(selected: selected, today: today) }
        let translation = Double(direction == .rightToLeft ? -x : x)
        guard let next = updated.scrub(translation: translation, today: today) else {
            if updated != dial { dial = updated }
            return
        }
        // Display the latest amount and rows together. Do not queue numeric
        // transitions or a second day change on release.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dial = updated
            tick &+= 1
            select(next)
        }
    }

}

/// A moving window keeps the ribbon small even for journals many years old.
struct MonthRibbon: View {
    let selected: String
    let today: String
    let move: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = String(selected.prefix(7))
        let first = current + "-01"
        let months = (-12...12).compactMap { offset -> (key: String, offset: Int)? in
            if offset == 0 { return (first, 0) }
            guard let key = DaybookPeriod.monthly.move(first, by: offset, today: "9999-12-31"),
                  key <= today else { return nil }
            return (key, offset)
        }
        return ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(months, id: \.key) { month in
                        if let date = PurchaseDay.date(month.key) {
                            monthButton(date, key: month.key, offset: month.offset).id(month.key)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: current, initial: true) { previous, _ in
                withAnimation(reduceMotion || previous == current ? nil : .smooth(duration: 0.28)) {
                    reader.scrollTo(first, anchor: .center)
                }
            }
        }
        .overlay(alignment: .top) { Color.journalRule.frame(height: 1) }
    }

    private func monthButton(_ date: Date, key: String, offset: Int) -> some View {
        let current = offset == 0
        return Button {
            guard !current else { return }
            if let day = DaybookPeriod.monthly.move(selected, by: offset, today: today) { move(day) }
        } label: {
            let style = Date.FormatStyle().month(.abbreviated)
            Text(date.formatted(key.hasSuffix("-01-01") ? style.year() : style))
                .font(.journal(.callout)).foregroundStyle(current ? Color.conversation : Color.daybookInk)
                .padding(.horizontal, 11).padding(.vertical, 3)
                .background(current ? Color.daybookInk : Color.clear, in: Capsule())
                .frame(minWidth: 58, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(date.formatted(.dateTime.month(.wide).year()))
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("ribbon-\(key)")
    }
}
