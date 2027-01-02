import SwiftUI

/// The two totals, peaks, and item columns always read selected period first.
struct TrendOverview<Intervals: View>: View {
    let data: SpendingTrends
    let selectPeriod: (Int) -> Void
    let compare: () -> Void
    let selectItem: (TrendScope) -> Void
    @ViewBuilder let intervals: () -> Intervals
    @AppStorage("showTrendPeaks") private var showsPeaks = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 37

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 6))
            layout {
                intervals()
                if !size.isAccessibilitySize { Spacer(minLength: 0) }
                toggle
            }
            summary.padding(.top, 15)
            if showsPeaks {
                TwinPeaks(left: data.current.paid, right: data.previous.paid)
                    .frame(height: 70)
                    .padding(.horizontal, -20).padding(.top, 5)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            } else {
                Divider().overlay(Color.journalRule).padding(.top, 18)
            }
            if data.scope != .all { ledger }
        }
        .buttonStyle(.plain)
    }

    private var toggle: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.23)) { showsPeaks.toggle() }
        } label: {
            MountainSeal(active: showsPeaks)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .padding(.trailing, -5)
        .accessibilityLabel("Twin peaks chart")
        .accessibilityValue(showsPeaks ? "On" : "Off")
        .accessibilityAddTraits(showsPeaks ? .isSelected : [])
        .accessibilityIdentifier("trendPeaksToggle")
    }

    private var summary: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            Menu {
                ForEach(Array(data.periods.indices.reversed()), id: \.self) { index in
                    let period = data.periods[index]
                    Button { selectPeriod(index) } label: {
                        if data.periodIndex == index { Label(period.heading, systemImage: "checkmark") }
                        else { Text(verbatim: period.heading) }
                    }
                    .accessibilityIdentifier("trendPeriod-\(period.start)")
                }
            } label: {
                total(data.current, selected: true)
            }
            .accessibilityLabel("Selected period, \(data.current.heading), \(amount(data.current)) \(data.currency.code)")
            .accessibilityIdentifier("trendPeriod")
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Button(action: compare) {
                total(data.previous, selected: false)
            }
            .accessibilityLabel("Compare with, \(data.previous.heading), \(amount(data.previous)) \(data.currency.code)")
            .accessibilityIdentifier("trendCompare")
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .overlay {
            if !size.isAccessibilitySize {
                Rectangle().fill(Color.journalRule).frame(width: 1)
            }
        }
    }

    private func amount(_ period: TrendPeriod) -> String {
        period.paid.map { data.currency.journalAmount($0) } ?? "—"
    }

    private func total(_ period: TrendPeriod, selected: Bool) -> some View {
        let longest = max(amount(data.current).count, amount(data.previous).count)
        let fontSize = totalSize * (longest > 9 ? 0.72 : longest > 7 ? 0.86 : 1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(verbatim: period.columnTitle).font(.journalMeta(.caption2)).textCase(.uppercase)
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.72)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Color.accentColor)
            }
            .foregroundStyle(Color.journalBody)
            Text(verbatim: amount(period))
                .font(.custom("EBGaramond-Medium", fixedSize: fontSize))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
            Text(verbatim: period.dateSpan).font(.footnote).foregroundStyle(Color.journalMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(selected ? .trailing : .leading, size.isAccessibilitySize ? 0 : 13)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var ledger: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("By item").font(.journal(.title3)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: data.currency.code).font(.journalMeta(.caption))
                    .foregroundStyle(Color.journalMuted)
            }
            .padding(.top, showsPeaks ? 10 : 16).padding(.bottom, 12)
            if data.current.pending + data.previous.pending > 0 {
                Text("\(data.current.pending + data.previous.pending) pending. Only confirmed payments count.")
                    .font(.footnote).foregroundStyle(Color.journalBody).padding(.bottom, 10)
            }
            if data.changes.isEmpty {
                Text("No recorded expenses in either period.").font(.footnote).foregroundStyle(Color.journalMuted)
            } else {
                if !size.isAccessibilitySize {
                    columns(nil).padding(.bottom, 8).accessibilityHidden(true)
                }
                Divider().overlay(Color.journalRule)
                LazyVStack(spacing: 0) {
                    ForEach(data.changes) { change in
                        Button { selectItem(change.scope) } label: {
                            columns(change).padding(.vertical, 9).frame(minHeight: 55)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(verbatim: rowDescription(change)))
                        .accessibilityIdentifier("trendItem-\(change.scope.title)")
                        Divider().overlay(Color.journalRuleSoft)
                    }
                }
                Text("A dash means no purchase was recorded.")
                    .font(.footnote).foregroundStyle(Color.journalMuted).padding(.vertical, 10)
            }
        }
    }

    private func rowDescription(_ change: TrendChange) -> String {
        func value(_ period: TrendPeriod) -> String {
            period.paid == nil ? "no recorded purchase" : amount(period) + " " + data.currency.code
        }
        return "\(change.scope.title), \(data.current.heading), \(value(change.current)), \(data.previous.heading), \(value(change.previous))"
    }

    @ViewBuilder private func columns(_ change: TrendChange?) -> some View {
        if let change, size.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: change.scope.title).font(.headline)
                LabeledContent(data.current.heading, value: amount(change.current))
                LabeledContent(data.previous.heading, value: amount(change.previous))
            }.font(.subheadline)
        } else {
            // Reuse identical widths for the header and every lazy row. The
            // chevron has its own slot, even in the header where it is hidden.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: change?.scope.title ?? "Item")
                    .font(change == nil ? .journalMeta(.caption2) : .subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                numericCell(change?.current, label: data.current.tableLabel(against: data.previous))
                numericCell(change?.previous, label: data.previous.tableLabel(against: data.current))
                    .foregroundStyle(Color.journalMuted)
                Image(systemName: "chevron.right").font(.caption2)
                    .frame(width: 11).foregroundStyle(Color.journalMuted).opacity(change == nil ? 0 : 1)
            }
            .textCase(change == nil ? .uppercase : nil)
            .foregroundStyle(change == nil ? Color.journalMuted : Color.daybookInk)
        }
    }

    private func numericCell(_ period: TrendPeriod?, label: String) -> some View {
        Text(verbatim: period.map(amount) ?? label)
            .font(period == nil ? .journalMeta(.caption2) : .journal(.headline))
            .monospacedDigit().lineLimit(period == nil ? 2 : 1).minimumScaleFactor(0.55)
            .multilineTextAlignment(.trailing)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
    }
}

extension TrendPeriod {
    var columnTitle: String {
        guard let day = PurchaseDay.date(start) else { return start }
        switch interval {
        case .weekly: return caption
        case .monthly: return day.formatted(.dateTime.month(.wide)) + (isPartial ? " so far" : "")
        case .yearly: return shortLabel + (isPartial ? " so far" : "")
        }
    }

    var dateSpan: String {
        guard let day = PurchaseDay.date(end) else { return end }
        if isPartial { return "Through " + day.formatted(.dateTime.day().month(.abbreviated).year()) }
        switch interval {
        case .weekly: return start.prefix(4) == last.prefix(4) ? shortYear : "\(start.prefix(4)) – \(last.prefix(4))"
        case .monthly: return DaybookPeriod.weekRange(start, last)
        case .yearly: return "Jan – Dec " + shortYear
        }
    }

    var shortYear: String { String(last.prefix(4)) }

    func tableLabel(against other: TrendPeriod) -> String {
        let base = interval == .weekly ? caption : shortLabel
        let same = interval == .weekly ? caption == other.caption : shortLabel == other.shortLabel
        return same ? base + " ’" + String(shortYear.suffix(2)) : base
    }
}

struct TrendBaselinePicker: View {
    let data: SpendingTrends
    let snapshot: LedgerSnapshot
    let choose: (String?) -> Void
    @State private var page: Int?
    @Environment(\.dynamicTypeSize) private var size

    private var interval: TrendInterval { data.current.interval }
    private var year: Int { page ?? Int(data.previous.shortYear) ?? 1 }
    private var latest: Int {
        let day = PurchaseDay.offset(data.current.start, by: -1) ?? data.previous.last
        return Int(day.prefix(4)) ?? year
    }
    private var earliest: Int {
        let first = snapshot.purchases.lazy
            .filter { $0.currency == data.currency && (data.scope == .all || $0.category == data.scope.category) }
            .compactMap { Int($0.paidDay.prefix(4)) }.min()
        return max(1, min(first ?? latest, latest - 1, Int(data.previous.shortYear) ?? latest))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DaybookSheetTitle(title: "Compare with")
            Text(verbatim: data.current.heading + " · " + data.scope.title + " · " + data.currency.code)
                .font(.footnote).foregroundStyle(Color.journalMuted)
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                shortcut("Previous " + interval.noun, start: nil)
                if interval == .monthly, let y = Int(data.current.shortYear), y > 1 {
                    let key = String(format: "%04d", y - 1) + String(data.current.start.dropFirst(4))
                    if let date = PurchaseDay.date(key) {
                        shortcut(date.formatted(.dateTime.month(.wide).year()), start: key)
                    }
                } else if interval == .weekly, let key = PurchaseDay.offset(data.current.start, by: -364) {
                    shortcut("52 weeks earlier", start: key)
                }
            }
            if interval != .yearly {
                HStack {
                    yearButton(-1, disabled: year <= earliest)
                    Spacer()
                    Text(verbatim: String(year)).font(.journal(.title3))
                    Spacer()
                    yearButton(1, disabled: year >= latest)
                }
            }
            if let options = try? data.comparisonOptions(in: snapshot, year: year) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(options) { period in
                                option(period).id(period.start)
                            }
                        }
                    }
                    .id(year)
                    .onAppear {
                        if options.contains(where: { $0.start == data.previous.start }) {
                            proxy.scrollTo(data.previous.start, anchor: .center)
                        }
                    }
                }
            } else {
                Text("Unable to calculate these totals.").font(.footnote)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20).padding(.top, 13)
        .presentationDetents([.fraction(0.78), .large])
    }

    private func shortcut(_ title: String, start: String?) -> some View {
        Button { choose(start) } label: {
            Text(verbatim: title).font(.footnote).padding(.horizontal, 13).padding(.vertical, 9)
                .background(Color.journalPale, in: Capsule()).frame(minHeight: 44)
        }
        .accessibilityIdentifier(start == nil ? "trendComparePrevious" : "trendCompareLastYear")
    }

    private func yearButton(_ offset: Int, disabled: Bool) -> some View {
        Button { page = year + offset } label: {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                .foregroundStyle(Color.accentColor).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(disabled)
        .accessibilityLabel(offset < 0 ? "Earlier year" : "Later year")
    }

    private func option(_ period: TrendPeriod) -> some View {
        let active = period.start == data.previous.start
        return Button { choose(period.start) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: period.columnTitle).font(.subheadline)
                JournalLeader()
                Text(verbatim: period.paid.map { data.currency.journalAmount($0) } ?? "—")
                    .font(.journal(.headline)).monospacedDigit().layoutPriority(1)
                Image(systemName: "checkmark").font(.footnote).opacity(active ? 1 : 0)
            }
            .foregroundStyle(active ? Color.accentColor : Color.daybookInk)
            .padding(.vertical, 9).frame(minHeight: 50).contentShape(Rectangle())
        }
        .overlay(alignment: .top) { Divider().overlay(Color.journalRuleSoft) }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("trendCompare-\(period.start)")
    }
}

private struct MountainSeal: View {
    let active: Bool

    var body: some View {
        Canvas { context, _ in
            let ink: Color = active ? .peakSealInk : .journalMuted
            func lines(_ strokes: [[CGPoint]], width: CGFloat) {
                var path = Path()
                for stroke in strokes {
                    guard let first = stroke.first else { continue }
                    path.move(to: first)
                    for point in stroke.dropFirst() { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(ink),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            lines([
                [CGPoint(x: 1.6, y: 18.5), CGPoint(x: 26.4, y: 18.5)],
                [CGPoint(x: 2.6, y: 18), CGPoint(x: 6, y: 13), CGPoint(x: 9.4, y: 8.9), CGPoint(x: 13.8, y: 14.4)],
                [CGPoint(x: 11, y: 18), CGPoint(x: 16.4, y: 9.9), CGPoint(x: 18.8, y: 5.5),
                 CGPoint(x: 22.8, y: 12.6), CGPoint(x: 25.8, y: 18)]
            ], width: 1.35)
            if active {
                lines([
                    [CGPoint(x: 9.5, y: 9.5), CGPoint(x: 7.7, y: 15), CGPoint(x: 5.7, y: 18)],
                    [CGPoint(x: 10.2, y: 11.3), CGPoint(x: 11.1, y: 14.7)],
                    [CGPoint(x: 18.9, y: 6.2), CGPoint(x: 17.9, y: 11.6), CGPoint(x: 14.4, y: 17.8)],
                    [CGPoint(x: 19, y: 9.2), CGPoint(x: 20.6, y: 14.2), CGPoint(x: 22.6, y: 18)],
                    [CGPoint(x: 18.4, y: 13.1), CGPoint(x: 17.3, y: 17.7)]
                ], width: 0.85)
                context.fill(Path(ellipseIn: CGRect(x: 9.65, y: 2.55, width: 3.7, height: 3.7)), with: .color(.chartClay))
            }
        }
        .frame(width: 28, height: 22)
        .scaleEffect(24.0 / 28.0)
        .frame(width: 35, height: 35)
        .background(active ? Color.peakSealFill : Color.clear, in: Circle())
        .overlay(Circle().stroke(active ? Color.chartSage.opacity(0.52) : Color.journalRule, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// Shared scale with no artificial minimum. Empty periods keep their dash
/// and never get a green peak implying that money was saved.
private struct TwinPeaks: View {
    let left: Int64?
    let right: Int64?
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        Canvas { context, size in
            let base = size.height - 4
            let top = CGFloat(max(1, left ?? 0, right ?? 0))
            var line = Path()
            line.move(to: CGPoint(x: 20, y: base))
            line.addLine(to: CGPoint(x: size.width - 20, y: base))
            context.stroke(line, with: .color(.journalLeader),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 4]))
            for (index, value) in [left, right].enumerated() {
                guard let value, value > 0 else { continue }
                let other = index == 0 ? right : left
                let color: Color
                if let other, other != value {
                    color = value > other ? .chartClay : .chartSage
                } else {
                    color = .journalMuted
                }
                let first = (index == 0) != (direction == .rightToLeft)
                let center = size.width * (first ? 0.265 : 0.735)
                draw(in: context, center: center, base: base, halfWidth: size.width * 0.30,
                     height: (base - 9) * CGFloat(value) / top, color: color, seed: index + 1)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func draw(in context: GraphicsContext, center: CGFloat, base: CGFloat, halfWidth: CGFloat,
                      height: CGFloat, color: Color, seed: Int) {
        var stamp = 31 + seed
        func noise() -> CGFloat {
            stamp = (stamp * 16807) % 2147483647
            return CGFloat(stamp) / 2147483647
        }
        var ridge = Path(), light = Path(), shade = Path()
        for i in -70...70 {
            let t = CGFloat(i) / 70
            let f = abs(t)
            let x = center + t * halfWidth
            let grain = 0.03 * sin(t * 18 + CGFloat(seed)) + 0.02 * (noise() - 0.5)
            let y = base - height * max(0, pow(1 - f, 1.65) + sin(.pi * f) * grain)
            let point = CGPoint(x: x, y: y)
            if i == -70 { ridge.move(to: point) } else { ridge.addLine(to: point) }
            let length = (base - y) * (0.35 + 0.7 * noise())
            let drift = (0.12 + 0.28 * noise()) * (i < 0 ? -1 : 1)
            let dx = (t * 1.1 + drift) * length
            let control = CGPoint(x: x + dx * 0.5 + noise() * 3 - 1.5, y: y + length * 0.36)
            let end = CGPoint(x: x + dx, y: y + length)
            if noise() < (i < 0 ? 0.72 : 0.24) {
                light.move(to: point)
                light.addQuadCurve(to: end, control: control)
            } else {
                shade.move(to: point)
                shade.addQuadCurve(to: end, control: control)
            }
        }
        var ink = context
        var fill = ridge
        fill.closeSubpath()
        ink.clip(to: fill)
        let wash = Gradient(colors: [color.opacity(0.59), color.opacity(0.03)])
        ink.fill(fill, with: .linearGradient(wash, startPoint: CGPoint(x: center, y: base - height),
                                             endPoint: CGPoint(x: center, y: base)))
        ink.stroke(shade, with: .color(color.opacity(0.52)), lineWidth: 1.1)
        ink.stroke(light, with: .color(Color.conversation.opacity(0.63)), lineWidth: 0.8)
        context.stroke(ridge, with: .color(color), lineWidth: 1.1)
        let tip = Path(ellipseIn: CGRect(x: center - 4, y: base - height - 4, width: 8, height: 8))
        context.fill(tip, with: .color(color))
        context.stroke(tip, with: .color(.conversation), lineWidth: 1.5)
    }
}
