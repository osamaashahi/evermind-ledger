import SwiftUI

extension DaybookPeriod {
    func title(for window: Window) -> String {
        guard let date = PurchaseDay.date(window.first) else { return window.first }
        switch self {
        case .daily: return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .weekly:
            guard let last = PurchaseDay.date(window.last) else { return window.first }
            let style = Date.FormatStyle().month(.abbreviated).day()
            return date.formatted(style) + " – " + last.formatted(style.year())
        case .monthly: return date.formatted(.dateTime.month(.wide).year())
        case .yearly: return String(window.first.prefix(4))
        }
    }
}

/// A week uses daily bars, a month uses a weekday-aligned grid, and a
/// year uses twelve month cells. Never compare amounts across currencies.
struct PeriodCalendar: View {
    let period: DaybookPeriod
    let window: DaybookPeriod.Window
    let today: String
    let selected: String
    let inspect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let columns = period == .yearly ? 4 : 7
        let groups = Dictionary(uniqueKeysWithValues: window.sections.map { ($0.id, $0) })
        let totals = window.summary.totals ?? [:]
        let currency = totals.count == 1 ? totals.keys.first : nil
        let amounts = groups.mapValues { group -> Int64 in
            guard let currency else { return 0 }
            return group.totals?[currency] ?? 0
        }
        let peak = max(1, amounts.values.max() ?? 0)
        VStack(spacing: 4) {
            if period == .monthly { weekdayHeadings }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 3) {
                if period == .monthly {
                    ForEach(0..<window.leading, id: \.self) { _ in Color.clear.frame(height: 1) }
                }
                ForEach(window.keys, id: \.self) { key in
                    let amount = amounts[key, default: 0]
                    cell(key, group: groups[key], fraction: CGFloat(amount) / CGFloat(peak),
                         comparable: currency != nil)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.vertical, 7)
        .overlay(alignment: .top) { Divider().overlay(Color.journalRule) }
        .overlay(alignment: .bottom) { Divider().overlay(Color.journalRule) }
    }

    private var weekdayHeadings: some View {
        let calendar = Calendar.current
        let names = calendar.shortStandaloneWeekdaySymbols
        return HStack(spacing: 3) {
            ForEach(0..<7, id: \.self) { i in
                Text(names[(i + calendar.firstWeekday - 1) % 7])
                    .textCase(.uppercase).font(.journalMeta(.caption2))
                    .foregroundStyle(Color.journalMuted)
                    .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
            }
        }.accessibilityHidden(true)
    }

    @ViewBuilder private func cell(_ key: String, group: Daybook.Day?, fraction: CGFloat, comparable: Bool) -> some View {
        if let date = PurchaseDay.date(key) {
            let year = period == .yearly
            let active = year ? key.prefix(7) == selected.prefix(7) : key == selected
            let isFuture = key > today && group == nil
            let tint = active ? Color.journalOnAction : Color.daybookInk
            Button { inspect(key) } label: {
                VStack(spacing: 3) {
                    if period == .weekly {
                        Text(date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.journalMeta(.caption2)).textCase(.uppercase)
                        if comparable {
                            ZStack(alignment: .bottom) {
                                Color.clear.frame(height: 42)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(active ? Color.journalAccent : Color.journalBody.opacity(0.75))
                                    .frame(width: 14, height: max(1, fraction * 42))
                                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: fraction)
                            }
                        }
                    }
                    Text(year ? date.formatted(.dateTime.month(.abbreviated)) : date.formatted(.dateTime.day()))
                        .font(.journal(.subheadline)).monospacedDigit()
                    if year && comparable {
                        GeometryReader { proxy in
                            Capsule().fill(tint.opacity(0.12))
                            Capsule().fill(active ? Color.journalAccent : tint)
                                .frame(width: proxy.size.width * fraction)
                        }.frame(height: 3).padding(.horizontal, 9)
                    } else {
                        Circle().fill((group?.pending ?? 0) > 0 ? Color.journalPending : tint)
                            .frame(width: 4, height: 4).opacity(group == nil ? 0 : 1)
                    }
                }
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.65)
                .padding(.vertical, 4).frame(maxWidth: .infinity, minHeight: year ? 50 : 41)
                .background(active ? Color.journalAction : Color.daybookInk.opacity(0.12 * Double(fraction)),
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .disabled(isFuture).opacity(isFuture ? 0.35 : 1)
            .accessibilityIdentifier("periodCell-\(key)")
            .accessibilityLabel(year ? date.formatted(.dateTime.month(.wide).year()) : date.formatted(date: .complete, time: .omitted))
            .accessibilityValue(group.map { "\($0.entries.count) entries, \($0.pending) pending" } ?? "No expenses")
        }
    }
}
