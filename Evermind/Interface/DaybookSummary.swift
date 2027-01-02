import SwiftUI

struct DaybookSummary: View {
    let period: DaybookPeriod
    let window: DaybookPeriod.Window
    let ridge: DaybookRidge
    let selected: String
    let today: String
    let entryCurrency: LedgerCurrency?
    let perform: (JournalAction) -> Void

    @Environment(SundialPicker.self) private var picker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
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
            header(phase: phase)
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
    private func header(phase: LunarPhase) -> some View {
        let totals = window.summary.totals
        let stacked = typeSize.isAccessibilitySize || (totals?.count ?? 0) > 1
        VStack(alignment: .leading, spacing: 0) {
            if stacked {
                HStack(spacing: 8) {
                    dateButton
                    Spacer(minLength: 0)
                    dial(phase: phase, size: 76)
                }
                totalDisplay(totals)
            } else {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        dateButton
                        totalDisplay(totals)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    dial(phase: phase, size: 112).offset(y: 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 10)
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
        Sundial(phase: phase, scrubbing: preview != nil)
            .frame(width: size, height: size)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { picker.source = $0 }
            .onChange(of: phase, initial: true) { _, target in picker.returning(to: target) }
            // Keep the original UIKit touch target alive throughout a hold.
            .opacity(picker.phase == nil ? 1 : 0)
            .animation(nil, value: picker.phase != nil)
            .overlay {
                SundialControl(picker: picker, period: period, phase: phase) { target in
                    if target != period { perform(.inspect(selected, target)) }
                }
            }
    }

    private func totalDisplay(_ totals: [LedgerCurrency: Int64]?) -> some View {
        let codes = totals?.keys.sorted { $0.code < $1.code } ?? []
        return Button {
            perform(.expenses(window.expenseScope(today: today)))
        } label: {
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
        .buttonStyle(.plain)
        .modifier(DaySwipe { delta in
            let forward = direction == .rightToLeft ? delta > 0 : delta < 0
            if let key = period.adjacent(to: selected, forward: forward, today: today) {
                move(to: key)
            }
        })
        .accessibilityIdentifier("dayTotal")
        .accessibilityLabel(Text(verbatim: spokenTotal(totals)))
        .accessibilityValue(period.rawValue)
        .accessibilityHint("Show all expenses for this period")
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
}
