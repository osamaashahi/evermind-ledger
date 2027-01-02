import SwiftUI

struct DaybookSheetTitle: View {
    let title: String
    var editQuestion: (() -> Void)? = nil
    var closeLabel = "Close"
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.journal(.title)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let editQuestion {
                Button(action: editQuestion) {
                    Image(systemName: "pencil").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Edit question").accessibilityIdentifier("editQuestion")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(closeLabel)
        }
        .foregroundStyle(Color.daybookInk)
    }
}

struct JournalBar: View {
    let page: JournalPage
    let period: DaybookPeriod
    let selected: String
    let today: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pending: Int
    let compactTotal: (label: String, scope: Daybook.Scope)?
    let backTitle: String
    let back: () -> Void
    let perform: (JournalAction) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let compactTotal {
                Button { perform(.expenses(compactTotal.scope)) } label: {
                    Text(verbatim: compactTotal.label)
                        .font(.journal(.headline)).monospacedDigit()
                        .lineLimit(2).minimumScaleFactor(0.65)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("compactDayTotal")
                .accessibilityHint("Show all expenses for this period")
            } else if page == .day {
                (Text(EvermindApp.displayName) + Text(".").foregroundColor(.journalAccent))
                    .font(.journalItalic(.largeTitle)).tracking(-1.2)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel(EvermindApp.displayName).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("daybookTitle")
            } else {
                Button(action: back) {
                    Label(backTitle, systemImage: "chevron.left").frame(minHeight: 44)
                }
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("backToDaybook")
            }
            Spacer(minLength: 0)
            if page == .day && compactTotal == nil {
                stepButton(-1)
                stepButton(1)
                Color.journalRule.frame(width: 1, height: 16).padding(.horizontal, 6)
            }
            Menu {
                if page != .day {
                    Button("Daybook") { perform(.page(.day)) }
                }
                if page != .all {
                    Button("All expenses") { perform(.page(.all)) }.accessibilityIdentifier("menuEntries")
                }
                Button("Trends") { perform(.sheet(.trends(.all, nil, 5))) }.accessibilityIdentifier("trends")
                if pending > 0 && page != .pending {
                    Button("Pending (\(pending))") { perform(.page(.pending)) }
                }
                Divider()
                Button("Settings") { perform(.sheet(.about)) }.accessibilityIdentifier("settings")
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("\(EvermindApp.displayName) menu").accessibilityIdentifier("daybookMenu")
        }
        .font(.body.weight(.medium))
        .foregroundStyle(Color.daybookInk)
        .padding(.leading, 22).padding(.trailing, 10)
        .padding(.vertical, 6)
    }

    private func stepButton(_ delta: Int) -> some View {
        let next = period.adjacent(to: selected, forward: delta > 0, today: today)
        let unit = period.unitName
        return Button {
            if let next {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { perform(.day(next)) }
            }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.footnote.weight(.medium)).foregroundStyle(Color.journalBody)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(next == nil)
        .opacity(next == nil ? 0.32 : 1)
        .accessibilityLabel(delta < 0 ? "Previous \(unit)" : "Next \(unit)")
        .accessibilityIdentifier(delta < 0 ? "previousPeriod" : "nextPeriod")
    }
}

struct JournalCalendar: View {
    let period: DaybookPeriod
    let selected: String
    let today: String
    let pick: (String) -> Void
    @State private var page = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                DaybookSheetTitle(title: period == .daily ? "Browse by date" : "Choose a \(period.unitName)")
                if period == .daily {
                    let limit = PurchaseDay.date(today) ?? .now
                    DatePicker("Date", selection: Binding(
                        get: { min(PurchaseDay.date(selected) ?? limit, limit) },
                        set: { pick(PurchaseDay.key($0)) }
                    ), in: ...limit, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                } else {
                    periodPicker
                }
            }.padding(20)
        }
        .presentationDetents([.height(526), .large])
        .presentationBackground(Color.conversation)
    }

    private var periodPicker: some View {
        let options = PeriodChoices(period: period, selected: selected, today: today, page: page)
        let columns = period == .weekly || typeSize.isAccessibilitySize ? 1 : 3
        return VStack(spacing: 12) {
            HStack {
                turnPage(-1, enabled: options.earlier)
                Text(options.title).font(.journal(.headline)).frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                turnPage(1, enabled: options.later)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 8) {
                ForEach(options.rows, id: \.key) { row in
                    let active = row.selection == selected
                    Button { pick(row.selection) } label: {
                        Text(row.title).font(.journal(.body)).multilineTextAlignment(.center)
                            .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(active ? Color.journalOnAction : Color.daybookInk)
                            .background(active ? Color.journalAction : Color.paper, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("periodChoice-\(row.key)")
                }
            }
            Button("This \(period.unitName)") { pick(today) }.frame(minHeight: 44)
                .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.daybookInk)
    }

    private func turnPage(_ step: Int, enabled: Bool) -> some View {
        let unit = period == .weekly ? "month" : period == .monthly ? "year" : "12 years"
        return Button { page += step } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel((step < 0 ? "Previous " : "Next ") + unit)
    }
}

/// Period choices share the journal's civil calendar. Shift from the original
/// selection so a short month never changes the anchor for subsequent pages.
private struct PeriodChoices {
    struct Row {
        let key: String
        let title: String
        let selection: String
    }

    let title: String
    let earlier: Bool
    let later: Bool
    let rows: [Row]

    init(period: DaybookPeriod, selected: String, today: String, page: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.firstWeekday = Calendar.current.firstWeekday
        calendar.timeZone = .gmt
        let anchor = PurchaseDay.date(selected, zone: .gmt) ?? .now
        let year = calendar.component(.year, from: anchor)
        let month = calendar.component(.month, from: anchor)
        let currentYear = Int(today.prefix(4)) ?? year

        switch period {
        case .weekly:
            let date = calendar.date(byAdding: .month, value: page, to: anchor) ?? anchor
            let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
            let key = PurchaseDay.key(start, zone: .gmt)
            title = PurchaseDay.date(key)?.formatted(.dateTime.month(.wide).year()) ?? key
            earlier = key > "0001-01-01"
            later = key.prefix(7) < today.prefix(7)
            let first = calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start
            let weekday = (calendar.component(.weekday, from: anchor) - calendar.firstWeekday + 7) % 7
            rows = (0..<6).compactMap { index in
                guard let week = calendar.date(byAdding: .weekOfYear, value: index, to: first),
                      calendar.component(.era, from: week) == 1 else { return nil }
                let day = PurchaseDay.key(week, zone: .gmt)
                guard day <= today, day.prefix(7) <= key.prefix(7),
                      let end = PurchaseDay.offset(day, by: 6),
                      let target = PurchaseDay.offset(day, by: weekday) else { return nil }
                return Row(key: day, title: DaybookPeriod.weekRange(day, end), selection: min(target, today))
            }
        case .monthly:
            let shown = year + page
            title = String(shown)
            earlier = shown > 1
            later = shown < currentYear
            rows = calendar.standaloneMonthSymbols.enumerated().compactMap { index, name in
                let key = String(format: "%04d-%02d-01", shown, index + 1)
                guard key <= today else { return nil }
                let step = page * 12 + index + 1 - month
                let target = period.move(selected, by: step, today: today) ?? selected
                return Row(key: key, title: name, selection: target)
            }
        case .yearly, .daily:
            let last = max(1, currentYear - ((currentYear - year) / 12) * 12 + page * 12)
            let first = max(1, last - 11)
            title = "\(first) – \(last)"
            earlier = first > 1
            later = last < currentYear
            rows = (first...last).map { shown in
                let target = period.move(selected, by: shown - year, today: today) ?? selected
                return Row(key: String(shown), title: String(shown), selection: target)
            }
        }
    }
}
