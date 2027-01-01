import SwiftUI

struct DaybookSummary: View {
    let period: DaybookPeriod
    let window: DaybookPeriod.Window
    let ridge: DaybookRidge
    let selected: String
    let today: String
    let entryCurrency: LedgerCurrency?
    let perform: (JournalAction) -> Void

    @AppStorage("daybookShowSundial") private var showSundial = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 64
    @State private var preview: Int?

    private var active: Int {
        if let preview, ridge.points.indices.contains(preview), !ridge.points[preview].future {
            return preview
        }
        return ridge.active
    }

    var body: some View {
        let point = ridge.points.indices.contains(active) ? ridge.points[active] : nil
        let day = point?.day ?? selected
        let phase = LunarPhase(day: day)
        VStack(alignment: .leading, spacing: 0) {
            header(phase: phase, point: point)
                .contentShape(Rectangle())
                .modifier(DaySwipe { delta in
                    let forward = direction == .rightToLeft ? delta > 0 : delta < 0
                    guard let key = period.adjacent(to: selected, forward: forward, today: today) else { return }
                    move(to: key)
                })
            if point != nil {
                RidgeTimeline(period: period, ridge: ridge, selected: selected, today: today,
                              active: active, phase: phase, preview: $preview,
                              choose: choose, move: move)
                    .id(period)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 5)))
                if !ridge.comparable {
                    Text("Totals shown separately. Tap a date to see its amounts.")
                        .font(.footnote).foregroundStyle(Color.journalMuted).padding(.bottom, 8)
                }
                if period == .monthly {
                    MonthRibbon(selected: selected, today: today, move: move)
                }
            }
        }
        .overlay(alignment: .bottom) { Color.journalRule.frame(height: 1) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: period)
        .sensoryFeedback(.selection, trigger: period)
        .onChange(of: period) { preview = nil }
        .onChange(of: selected) { preview = nil }
    }

    private func move(to key: String) {
        preview = nil
        guard key != selected else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.30)) { perform(.day(key)) }
    }

    private func choose(_ point: DaybookRidge.Point) {
        guard !point.future else { return }
        preview = nil
        switch period {
        case .daily, .weekly: move(to: point.selection)
        case .monthly: perform(.inspect(point.key, .daily))
        case .yearly: perform(.inspect(point.selection, .monthly))
        }
    }

    @ViewBuilder
    private func header(phase: LunarPhase, point: DaybookRidge.Point?) -> some View {
        let totals = window.summary.totals
        let stacked = typeSize.isAccessibilitySize || (totals?.count ?? 0) > 1
        VStack(alignment: .leading, spacing: 0) {
            if stacked {
                HStack(spacing: 8) {
                    dateButton
                    Spacer(minLength: 0)
                    if showSundial { dial(phase: phase, size: 76) }
                }
                totalButton(totals)
            } else {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        dateButton
                        totalButton(totals)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if showSundial {
                        dial(phase: phase, size: 112)
                            .offset(y: 16)
                            .transition(reduceMotion ? .identity : .opacity)
                    }
                }
            }
            details(point)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }

    private var dateButton: some View {
        Button { perform(.sheet(.dates)) } label: {
            HStack(spacing: 5) {
                Text(period.title(for: window, today: today))
                    .contentTransition(reduceMotion ? .identity : .opacity)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.journalMeta(.footnote))
            .textCase(.uppercase).tracking(0.55)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(0.78)
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("chooseDate")
    }

    private func dial(phase: LunarPhase, size: CGFloat) -> some View {
        Button { perform(.sheet(.dates)) } label: {
            Sundial(phase: phase, scrubbing: preview != nil).frame(width: size, height: size).contentShape(Circle())
        }
        .accessibilityIdentifier("daybookSundial")
        .accessibilityHidden(false)
        .accessibilityLabel("Choose date")
        .accessibilityValue(scheme == .dark
            ? "\(phase.name), \(phase.percent)% illuminated"
            : "Day \(phase.yearDay) of \(phase.yearLength)")
    }

    private func totalButton(_ totals: [LedgerCurrency: Int64]?) -> some View {
        let codes = totals?.keys.sorted { $0.code < $1.code } ?? []
        return Button { perform(.cyclePeriod) } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let totals {
                    if totals.isEmpty {
                        figure(0, currency: entryCurrency, compact: false)
                    } else {
                        ForEach(codes, id: \.code) { code in
                            figure(totals[code, default: 0], currency: code, compact: codes.count > 1)
                        }
                    }
                } else { Text("Total unavailable").font(.headline) }
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("dayTotal")
        .accessibilityLabel(Text(verbatim: spokenTotal(totals)))
        .accessibilityValue(period.rawValue)
        .accessibilityHint("Switch to \(period.next.rawValue.lowercased()) view")
    }

    private func spokenTotal(_ totals: [LedgerCurrency: Int64]?) -> String {
        guard let totals else { return "Total unavailable" }
        if totals.isEmpty { return entryCurrency.map { "\($0.code) \($0.formatted(0))" } ?? "0" }
        return totals.sorted { $0.key.code < $1.key.code }.map { currency, amount in
            "\(currency.code) \(currency.formatted(amount))"
        }.joined(separator: ", ")
    }

    private func figure(_ amount: Int64, currency: LedgerCurrency?, compact: Bool) -> some View {
        let text = currency?.journalAmount(amount) ?? "0"
        let large = text.count > 8 || typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        let size = compact || large ? amountSize * 0.66 : amountSize
        return layout {
            Text(verbatim: text)
                .font(.custom("EBGaramond-Medium", fixedSize: size))
                .monospacedDigit().tracking(-1.7)
                .minimumScaleFactor(0.22).lineLimit(1)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: amount)
                .accessibilityIdentifier("todayAmount")
            if let currency {
                Text(currency.code).font(.journalMeta(.caption)).fixedSize()
            }
            if period == .weekly && window.last > today && text.count <= 5 && !compact && !large {
                Text("so far").font(.journalItalic(.footnote)).foregroundStyle(Color.journalMuted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(Color.daybookInk)
    }

    @ViewBuilder
    private func details(_ point: DaybookRidge.Point?) -> some View {
        if let point, preview != nil {
            HStack(spacing: 4) {
                Button { choose(point) } label: {
                    HStack(spacing: 5) {
                        Text(point.caption(for: period)).textCase(.uppercase)
                            .font(.journalMeta(.caption2)).foregroundStyle(Color.accentColor)
                        Text(point.valueLabel).font(.journal(.subheadline)).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.accentColor)
                    }
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.7)
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("ridgeReadout")
                .accessibilityHint(period == .yearly ? "Open month" : "Open \(period == .weekly ? "week" : "day")")
                Button { preview = nil } label: {
                    Image(systemName: "xmark").font(.footnote)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Close amount preview")
                .accessibilityIdentifier("clearRidgePreview")
            }
            .accessibilityAction(.escape) { preview = nil }
        } else {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 7))
            layout {
                Menu {
                    ForEach(DaybookPeriod.allCases, id: \.rawValue) { view in
                        Button {
                            if view != period { perform(.inspect(selected, view)) }
                        } label: {
                            if view == period { Label(view.rawValue, systemImage: "checkmark") }
                            else { Text(view.rawValue) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(period.rawValue).font(.journal(.subheadline))
                        Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Color.accentColor)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("currentPeriod")
                if !typeSize.isAccessibilitySize { Color.journalRule.frame(width: 1, height: 13) }
                counts
            }
            .font(.footnote)
        }
    }

    private var counts: some View {
        let count = window.summary.entries.count
        let pending = window.summary.pending
        return HStack(spacing: 4) {
            Text(count == 1 ? "1 entry" : "\(count) entries").foregroundStyle(Color.journalBody)
            if pending > 0 {
                Text("·").foregroundStyle(Color.journalBody)
                Button { perform(.page(.pending)) } label: {
                    HStack(spacing: 2) {
                        Text("\(pending) pending")
                        Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                }
                .foregroundStyle(Color.journalPending)
                .accessibilityIdentifier("pendingCount")
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.78)
    }
}
