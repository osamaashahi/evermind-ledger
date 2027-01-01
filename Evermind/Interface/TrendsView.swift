import SwiftUI

/// A read-only view over the same journal snapshot as the day list. The
/// selected bar always shows the whole recorded amount for that month.
struct TrendsView: View {
    let snapshot: LedgerSnapshot
    let currency: LedgerCurrency
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var chosenCurrency: LedgerCurrency?
    @State private var scope = TrendScope.all
    @State private var month = 5
    @State private var overlay: Overlay?
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 48

    private enum Overlay: Int, Identifiable {
        case filter, receipts, calculation
        var id: Int { rawValue }
    }

    private var code: LedgerCurrency { chosenCurrency ?? currency }

    var body: some View {
        let report = Result {
            try SpendingTrends(snapshot: snapshot, today: PurchaseDay.key(.now),
                               currency: code, scope: scope, month: month)
        }
        VStack(spacing: 0) {
            header
            ScrollView {
                switch report {
                case .success(let data):
                    content(data)
                case .failure(let error):
                    Text(error.localizedDescription).padding(20)
                }
            }
            .id(scope)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.daybookInk)
        .presentationBackground(Color.conversation)
        .presentationCornerRadius(25)
        .sheet(item: $overlay) { sheet in
            Group {
                if sheet == .filter {
                    TrendBrowser(snapshot: snapshot, currency: code, scope: scope) { currency, target in
                        chosenCurrency = currency
                        scope = target
                        overlay = nil
                    }
                } else if case .success(let data) = report {
                    TrendDetails(data: data, calculating: sheet == .calculation)
                }
            }
            .foregroundStyle(Color.daybookInk)
            .presentationBackground(Color.conversation)
            .presentationCornerRadius(25)
            .modifier(PrivacyCover())
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if let parent = scope.parent {
                Button { scope = parent } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .padding(.leading, -12).padding(.trailing, -8)
                .accessibilityLabel(parent == .all ? "Back to Trends" : "Back to \(parent.title)")
                .accessibilityIdentifier("trendsBack")
            }
            Text(verbatim: scope == .all ? "Trends" : scope.title)
                .font(.journal(.title)).lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { overlay = .filter } label: {
                HStack(spacing: 4) {
                    Text(scope == .all ? "All spending" : "Filter")
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("trendsFilter")
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
        }
        .buttonStyle(.plain)
        .padding(.leading, 20).padding(.trailing, 10).padding(.top, 12).padding(.bottom, 3)
    }

    private func content(_ data: SpendingTrends) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(data)
            Divider().overlay(Color.journalRule)
            TrendChart(data: data, month: $month)
                .padding(.top, 12).padding(.bottom, 7)
            Divider().overlay(Color.journalRule)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("What changed").font(.journal(.title2)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(verbatim: "\(data.previous.caption) → \(data.current.caption)")
                    .foregroundStyle(Color.journalMuted).font(.caption).multilineTextAlignment(.trailing)
            }
            .frame(minHeight: 49)
            if data.current.end != data.selected.end {
                Text("The total above includes \(data.selected.caption). The comparison uses the same number of days in both months.")
                    .trendNote()
            }
            if data.current.pending > 0 || data.previous.pending > 0 {
                Text("Partial comparison · \(data.current.pending + data.previous.pending) pending. Only confirmed payments count.")
                    .trendNote()
            }
            if case .item = scope {
                TrendComparison(data: data)
            } else if data.changes.isEmpty {
                Text("No confirmed expenses in these periods. Select another month or currency.")
                    .trendNote()
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(data.changes) { change in
                        changeRow(change)
                        Divider().overlay(Color.journalRuleSoft)
                    }
                }
            }
            HStack {
                Spacer(minLength: 0)
                Button { overlay = .receipts } label: {
                    HStack(spacing: 4) {
                        Text(scope.isBill ? "View bills" : "View expenses")
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("trendReceipts")
                Spacer(minLength: 0)
                if case .item = scope {
                    Button("How calculated") { overlay = .calculation }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("trendCalculation")
                }
            }
            .font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 20).padding(.bottom, 20)
    }

    private func hero(_ data: SpendingTrends) -> some View {
        let period = data.selected
        let count = period.purchases.count
        let amount = period.paid.map { code.journalAmount($0) } ?? "—"
        let compact = amount.count > 8 || size.isAccessibilitySize
        return Button { overlay = .receipts } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: period.heading)
                    .font(.journalMeta(.caption)).textCase(.uppercase).tracking(0.7)
                    .foregroundStyle(Color.journalBody)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: amount)
                        .font(.custom("EBGaramond-Medium", fixedSize: totalSize))
                        .tracking(-1.5).lineLimit(1).minimumScaleFactor(0.35)
                    Text(code.code).font(.journalMeta(.footnote)).fixedSize()
                }
                .monospacedDigit()
                if let delta = data.delta {
                    HStack(spacing: 5) {
                        Text(verbatim: delta == 0 ? "No change" : "\(code.signedTrend(delta)) \(code.code)")
                            .foregroundStyle(trendColor(delta)).fontWeight(.semibold)
                        Text(verbatim: "vs \(data.previous.caption)").foregroundStyle(Color.journalBody)
                    }
                    .font(.footnote)
                } else {
                    Text(data.missingMessage).font(.footnote).foregroundStyle(Color.journalBody)
                }
                HStack(spacing: 4) {
                    Text(scope.isBill ? (count == 1 ? "1 bill" : "\(count) bills")
                         : (count == 1 ? "1 expense" : "\(count) expenses"))
                    if period.pending > 0 { Text("· \(period.pending) pending") }
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .font(.caption).foregroundStyle(Color.journalBody).padding(.top, 5)
            }
            .multilineTextAlignment(.leading)
            .shadow(color: .conversation, radius: 3)
            .padding(.vertical, 8)
            .frame(minHeight: 155)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                JournalLandscape().padding(.horizontal, -20).opacity(compact ? 0.22 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("View the payments behind this total")
        .accessibilityIdentifier("trendsTotal")
    }

    private func changeRow(_ change: TrendChange) -> some View {
        let target = change.scope
        let label = target.title
        let from = change.previous.paid.map { code.journalAmount($0) } ?? "—"
        let to = change.current.paid.map { code.journalAmount($0) } ?? "—"
        let identifier: String
        if case .category(let category) = target {
            identifier = "trendCategory-\(category.rawValue)"
        } else {
            identifier = "trendItem-\(label)"
        }
        return Button { scope = target } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(verbatim: label).font(.body).multilineTextAlignment(.leading)
                        JournalLeader()
                        Text(verbatim: change.delta.map { $0 == 0 ? "Same" : code.signedTrend($0) } ?? "—")
                            .font(.journal(.headline)).foregroundStyle(trendColor(change.delta))
                            .monospacedDigit().layoutPriority(1)
                    }
                    Text(verbatim: "\(code.code) \(from) → \(to)")
                        .font(.caption).foregroundStyle(Color.journalMuted)
                }
                Image(systemName: "chevron.right").font(.caption2)
            }
            .padding(.vertical, 7)
            .frame(minHeight: 53)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Monthly chart

private enum TrendMeasure: Hashable { case paid, quantity, rate }

private struct TrendChart: View {
    let data: SpendingTrends
    @Binding var month: Int
    @State private var choice = TrendMeasure.paid
    @Environment(\.layoutDirection) private var direction
    @GestureState private var scrubbing = false
    private var measure: TrendMeasure { data.unit == nil ? .paid : choice }

    var body: some View {
        let values = data.months.map { value($0) }
        let peak = values.compactMap { $0 }.max() ?? 1
        VStack(spacing: 8) {
            if let unit = data.unit {
                Picker("Measure", selection: $choice) {
                    Text("Paid").tag(TrendMeasure.paid)
                    Text(data.scope.isElectricity ? "Usage" : "Quantity").tag(TrendMeasure.quantity)
                    Text("\(data.currency.code) / \(unit)").tag(TrendMeasure.rate)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("trendMetric")
            } else {
                HStack {
                    Text("Monthly spending").font(.journal(.title3))
                    Spacer(minLength: 4)
                    if let last = data.months.last, last.isPartial {
                        hatch.frame(width: 11, height: 11)
                        Text("\(last.shortMonth) to date").font(.caption).foregroundStyle(Color.journalMuted)
                    }
                }
            }
            GeometryReader { proxy in
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(data.months.indices, id: \.self) { i in
                        bar(data.months[i], index: i, number: values[i], peak: peak)
                    }
                }
                .frame(height: proxy.size.height, alignment: .bottom)
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 10)
                    .updating($scrubbing) { value, active, _ in
                        active = abs(value.translation.width) > abs(value.translation.height)
                    }
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height),
                              proxy.size.width > 0, !data.months.isEmpty else { return }
                        let fraction = min(1, max(0, value.location.x / proxy.size.width))
                        let position = direction == .rightToLeft ? 1 - fraction : fraction
                        let index = min(data.months.count - 1, Int(position * CGFloat(data.months.count)))
                        if index != month { month = index }
                    })
            }
            .frame(height: 166)
            .sensoryFeedback(.selection, trigger: month)
            if let unit = data.unit, let last = data.months.last {
                HStack {
                    Text(verbatim: axis(unit))
                    Spacer()
                    if last.isPartial {
                        Text(verbatim: data.scope.isBill && last.paid == nil
                             ? "\(last.shortMonth) · No bill yet" : last.caption)
                    }
                }
                .font(.caption).foregroundStyle(Color.journalMuted)
            }
        }
    }

    private var hatch: some View {
        Canvas { context, bounds in
            var path = Path()
            for x in stride(from: -bounds.height, to: bounds.width, by: 6) {
                path.move(to: CGPoint(x: x, y: bounds.height))
                path.addLine(to: CGPoint(x: x + bounds.height, y: 0))
            }
            context.stroke(path, with: .color(.journalBody), lineWidth: 1.2)
        }
        .clipped()
    }

    private func axis(_ unit: String) -> String {
        switch measure {
        case .paid: return "Paid in \(data.currency.code)"
        case .quantity: return (data.scope.isElectricity ? "Usage" : "Quantity") + " in \(unit)"
        case .rate: return "Average cost per \(unit)"
        }
    }

    private func value(_ period: TrendPeriod) -> Decimal? {
        switch measure {
        case .paid: return period.paid.map { Decimal($0) }
        case .quantity: return period.quantity
        case .rate: return period.rate
        }
    }

    private func bar(_ period: TrendPeriod, index: Int, number: Decimal?, peak: Decimal) -> some View {
        let active = index == month
        let fraction = peak > 0 ? NSDecimalNumber(decimal: (number ?? 0) / peak).doubleValue : 0
        let label = data.display(period, measure: measure)
        let amount = number == nil ? "No record" : "\(label) \(axis(data.unit ?? ""))"
        return Button { if !scrubbing { month = index } } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(verbatim: label)
                    .font(.journalMeta(.caption2)).lineLimit(1).minimumScaleFactor(0.63)
                    .foregroundStyle(active ? Color.daybookInk : Color.journalBody)
                    .padding(.bottom, 4)
                Group {
                    if number == nil {
                        Rectangle().fill(Color.journalLeader)
                    } else if period.isPartial {
                        hatch.overlay(Rectangle().stroke(active ? Color.daybookInk : Color.clear))
                    } else {
                        Rectangle().fill(active ? Color.daybookInk : Color.daybookInk.opacity(0.4))
                    }
                }
                .frame(maxWidth: 36)
                .frame(height: number == nil ? 1 : max(2, CGFloat(fraction) * 106))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                Rectangle().fill(Color.journalLeader).frame(height: 0.75)
                Text(verbatim: period.shortMonth)
                    .font(.caption).fontWeight(active ? .semibold : .regular)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(active ? Color.daybookInk : Color.journalMuted)
                    .frame(height: 26)
                Circle().fill(active ? Color.accentColor : Color.clear).frame(width: 4, height: 4)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(period.heading), \(amount)")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("trendMonth-\(period.start.prefix(7))")
    }
}

// MARK: - Why the total changed

private struct TrendComparison: View {
    let data: SpendingTrends
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: explanation)
                .font(.journalItalic(.title3))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            if !size.isAccessibilitySize {
                HStack {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    cell(data.previous.shortMonth)
                    cell(data.current.shortMonth)
                    cell("Change")
                }
                .font(.journalMeta(.caption2)).textCase(.uppercase)
                .foregroundStyle(Color.journalMuted).padding(.bottom, 5)
                .accessibilityHidden(true)
            }
            line("Paid (\(data.currency.code))", .paid)
            if let unit = data.unit {
                line((data.scope.isElectricity ? "Usage" : "Quantity") + " (\(unit))", .quantity)
                line("\(data.currency.code) / \(unit)", .rate)
            }
            Divider().overlay(Color.journalRule)
        }
    }

    private var explanation: String {
        guard let change = data.delta else { return data.missingMessage + "." }
        if data.current.pending + data.previous.pending > 0 {
            return "The amounts may change when pending entries are completed."
        }
        if data.scope.isBill, data.current.purchases.count != 1 || data.previous.purchases.count != 1 {
            return "The number of bills can affect the total. Check the individual payments."
        }
        guard let unit = data.unit, data.breakdown != nil,
              let now = data.current.quantity, let then = data.previous.quantity,
              let rate = data.current.rate, let earlier = data.previous.rate else {
            if data.scope.isElectricity { return "Usage unavailable. Both bills need a quantity in kWh." }
            return change == 0 ? "The amount paid stayed the same." : "There are no comparable quantities for these payments."
        }
        let quantity = now == then ? "The same quantity" :
            "\(trendNumber((now - then).magnitude)) \(unit) \(now > then ? "more" : "less")"
        if rate == earlier {
            return "\(quantity), at the same average cost of \(data.currency.code) \(data.rateText(rate)) per \(unit)."
        }
        return "\(quantity), with a \(rate > earlier ? "higher" : "lower") average cost per \(unit)."
    }

    private func cell(_ value: String) -> some View {
        Text(verbatim: value).lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private func line(_ title: String, _ measure: TrendMeasure) -> some View {
        let from = data.display(data.previous, measure: measure)
        let to = data.display(data.current, measure: measure)
        let change = data.changeText(measure)
        Divider().overlay(Color.journalRuleSoft)
        Group {
            if size.isAccessibilitySize || max(from.count, to.count, change.count) > 9 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title).fontWeight(.medium)
                    LabeledContent(data.previous.shortMonth, value: from)
                    LabeledContent(data.current.shortMonth, value: to)
                    LabeledContent("Change", value: change)
                }
            } else {
                HStack {
                    Text(verbatim: title).frame(maxWidth: .infinity, alignment: .leading)
                        .font(.footnote).foregroundStyle(Color.journalBody)
                    cell(from)
                    cell(to)
                    cell(change).foregroundStyle(trendColorForText(change)).fontWeight(.semibold)
                }
                .font(measure == .paid ? .journal(.headline) : .subheadline)
            }
        }
        .monospacedDigit().padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(data.previous.caption) \(from), \(data.current.caption) \(to), change \(change)")
    }

    private func trendColorForText(_ value: String) -> Color {
        if value.hasPrefix("+") { return .accentColor }
        if value.hasPrefix("−") { return .daybookInk }
        return .journalMuted
    }
}

// MARK: - Read-only drill-down

private struct TrendDetails: View {
    let data: SpendingTrends
    let calculating: Bool
    private var code: LedgerCurrency { data.currency }

    var body: some View {
        VStack(spacing: 8) {
            DaybookSheetTitle(title: calculating ? "How calculated" : data.scope.title)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if calculating {
                        calculation
                    } else {
                        receipts(data.selected)
                        receipts(data.previous)
                        Text("Only confirmed payments count. Tap an entry for details.")
                            .trendNote().padding(.top, 12)
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.horizontal, 20).padding(.top, 13)
    }

    @ViewBuilder private func receipts(_ period: TrendPeriod) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: period.heading).font(.journalMeta(.caption)).textCase(.uppercase)
            Spacer()
            Text(verbatim: code.code + " " + (period.paid.map { code.journalAmount($0) } ?? "—"))
                .font(.subheadline.weight(.medium)).monospacedDigit()
        }
        .padding(.top, 15).padding(.bottom, 7)
        if period.purchases.isEmpty {
            Text(data.scope.isBill ? "No bill recorded." : "No expense recorded.").trendNote()
        }
        ForEach(period.purchases) { purchase in
            DisclosureGroup {
                VStack(spacing: 8) {
                    LabeledContent("Category", value: purchase.category.title)
                    if let shop = purchase.shop { LabeledContent("Shop", value: shop) }
                    if let quantity = purchase.quantity {
                        LabeledContent("Quantity", value: localizedQuantity(quantity))
                    }
                    if let price = purchase.unitPrice, !LedgerQuantity.isElectricity(purchase.item) || price.per == "kWh" {
                        LabeledContent("Average cost", value: price.label)
                    }
                    LabeledContent("Paid", value: purchase.price)
                }
                .font(.footnote).padding(.bottom, 12)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: purchase.itemWithVariety)
                        JournalLeader()
                        Text(verbatim: code.journalAmount(purchase.amountMinor))
                            .font(.journal(.headline)).layoutPriority(1)
                    }
                    Text(verbatim: receiptLabel(purchase))
                        .font(.caption).foregroundStyle(Color.journalMuted)
                }
                .padding(.vertical, 11)
            }
            .padding(.horizontal, 14).background(Color.paper)
            Divider().overlay(Color.journalRuleSoft)
        }
        if period.pending > 0 {
            Text("\(period.pending) pending").trendNote()
        }
    }

    private func receiptLabel(_ purchase: Purchase) -> String {
        let date = PurchaseDay.date(purchase.paidDay)?.formatted(.dateTime.day().month(.abbreviated).year())
        return [date ?? purchase.paidDay, purchase.quantity.map { localizedQuantity($0) }, purchase.shop]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var calculation: some View {
        if let split = data.breakdown, let delta = data.delta {
            VStack(spacing: 12) {
                LabeledContent(data.scope.isElectricity ? "Usage" : "Quantity",
                               value: "\(code.signedTrend(split.usage)) \(code.code)")
                LabeledContent("Average cost", value: "\(code.signedTrend(split.cost)) \(code.code)")
                Divider().overlay(Color.journalRule)
                LabeledContent("Total change", value: "\(code.signedTrend(delta)) \(code.code)")
                    .fontWeight(.semibold)
            }
            .monospacedDigit().padding(14).ledgerPanel()
            Text("Average cost").font(.journal(.title3)).padding(.top, 18)
            Text("We divide the total paid by the total quantity after converting compatible units. Each variety is compared separately.")
                .padding(.top, 6)
            if split.usage != 0 && split.cost != 0 {
                Text("The quantity effect uses the change in quantity at the average of both unit costs. The price effect uses the change in unit cost at the average of both quantities.")
                    .padding(.top, 12)
            }
        } else {
            Text("We need confirmed amounts and comparable quantities in both periods to explain how much of the change came from quantity and average cost.")
        }
        if data.scope.isElectricity {
            Text("Average cost includes taxes and fixed fees in the bill. It may differ from the tariff. Usage comparisons require one bill with kWh in each month.")
                .padding(.top, 12)
        }
        Text("Comparison dates").font(.journal(.title3)).padding(.top, 18)
        Text(verbatim: data.previous.heading + " → " + data.current.heading).padding(.top, 6)
        Text(data.scope.isBill
             ? "Bills use their payment date. The previous month is shown in full because payment dates can vary. Check that both bills cover similar periods."
             : "An unfinished month is compared with the same days of the previous month. Missing entries are left blank.")
            .padding(.top, 12)
    }
}

private struct TrendBrowser: View {
    let snapshot: LedgerSnapshot
    let currency: LedgerCurrency
    let scope: TrendScope
    let choose: (LedgerCurrency, TrendScope) -> Void
    @State private var search = ""

    var body: some View {
        let options = SpendingTrends.scopes(in: snapshot, currency: currency)
        let currencies = SpendingTrends.currencies(in: snapshot)
        VStack(spacing: 8) {
            DaybookSheetTitle(title: "Show trends for")
            TextField("Search categories or items", text: $search)
                .autocorrectionDisabled().ledgerInput(focused: false)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if currencies.count > 1 && search.isEmpty {
                        Picker("Currency", selection: Binding(get: { currency }, set: { choose($0, .all) })) {
                            ForEach(currencies, id: \.self) { code in Text(code.code).tag(code) }
                        }
                        .pickerStyle(.menu).padding(.vertical, 5)
                    }
                    ForEach(options.filter { $0 == .all || $0.parent == .all }) { option in
                        if search.isEmpty || option.title.localizedStandardContains(search) { row(option) }
                    }
                    ForEach(options) { option in
                        if case .item = option, search.isEmpty || option.title.localizedStandardContains(search) {
                            row(option)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 20).padding(.top, 13)
    }

    private func row(_ option: TrendScope) -> some View {
        Button { choose(currency, option) } label: {
            HStack(spacing: 8) {
                Text(verbatim: option.title)
                Spacer()
                if case .item(let category, _, _) = option {
                    Text(category.title).font(.caption).foregroundStyle(Color.journalMuted)
                }
                if option.id == scope.id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Divider().overlay(Color.journalRuleSoft) }
    }
}

// MARK: - Shared presentation

private extension TrendPeriod {
    var shortMonth: String {
        PurchaseDay.date(start)?.formatted(.dateTime.month(.abbreviated)) ?? String(start.prefix(7))
    }

    var caption: String { prefixDays + shortMonth }

    var heading: String {
        guard let date = PurchaseDay.date(start) else { return start }
        return prefixDays + date.formatted(.dateTime.month(.wide).year())
    }

    private var prefixDays: String {
        guard isPartial, let day = Int(end.suffix(2)) else { return "" }
        return day == 1 ? "1 " : "1–\(day) "
    }
}

private extension SpendingTrends {
    var missingMessage: String {
        if current.paid == nil {
            return scope.isBill ? "No bill recorded for \(current.caption)" : "No payments for \(current.caption)"
        }
        return "No payment for \(previous.caption)"
    }

    func display(_ period: TrendPeriod, measure: TrendMeasure) -> String {
        switch measure {
        case .paid: return period.paid.map { currency.journalAmount($0) } ?? "—"
        case .quantity: return period.quantity.map { trendNumber($0) } ?? "—"
        case .rate: return period.rate.map { rateText($0) } ?? "—"
        }
    }

    func rateText(_ value: Decimal) -> String {
        let major = Decimal(sign: .plus, exponent: -currency.scale, significand: value.magnitude)
        return trendNumber(major, places: max(currency.scale, 4))
    }

    func changeText(_ measure: TrendMeasure) -> String {
        if measure == .paid {
            return delta.map { $0 == 0 ? "Same" : currency.signedTrend($0) } ?? "—"
        }
        let rate = measure == .rate
        guard let now = rate ? current.rate : current.quantity,
              let then = rate ? previous.rate : previous.quantity else { return "—" }
        let value = now - then
        if value == 0 { return "Same" }
        return (value > 0 ? "+" : "−") + (rate ? rateText(value) : trendNumber(value.magnitude))
    }
}

private func trendNumber(_ value: Decimal, places: Int = 9) -> String {
    let threshold = Decimal(sign: .plus, exponent: -places, significand: 1)
    if value > 0 && value < threshold { return "<" + threshold.formatted(.number.precision(.fractionLength(0...places))) }
    return value.formatted(.number.precision(.fractionLength(0...places)))
}

private extension LedgerCurrency {
    func signedTrend(_ value: Int64) -> String {
        (value > 0 ? "+" : "") + journalAmount(value)
    }
}

private func trendColor(_ value: Int64?) -> Color {
    guard let value, value != 0 else { return .journalMuted }
    return value > 0 ? .accentColor : .daybookInk
}

private extension Text {
    func trendNote() -> some View {
        self.font(.footnote).foregroundStyle(Color.journalBody)
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 6)
    }
}
