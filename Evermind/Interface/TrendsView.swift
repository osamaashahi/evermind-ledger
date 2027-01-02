import SwiftUI

/// A read-only view over the same journal snapshot as the day list. The
/// optional comparison excludes one payment locally without editing the ledger.
struct TrendsView: View {
    let snapshot: LedgerSnapshot
    let currency: LedgerCurrency
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var chosenCurrency: LedgerCurrency?
    @State private var scope = TrendScope.all
    @State private var month = 5
    @State private var overlay: Overlay?
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 42
    @State private var setAside: UUID?

    init(snapshot: LedgerSnapshot, currency: LedgerCurrency, initialScope: TrendScope = .all, initialMonth: Int = 5) {
        self.snapshot = snapshot
        self.currency = currency
        _scope = State(initialValue: initialScope)
        _month = State(initialValue: initialMonth)
    }

    private enum Overlay: Int, Identifiable {
        case filter, receipts, calculation
        var id: Int { rawValue }
    }

    private var code: LedgerCurrency { chosenCurrency ?? currency }

    var body: some View {
        let today = PurchaseDay.key(.now)
        let report = Result {
            try SpendingTrends(snapshot: snapshot, today: today, currency: code, scope: scope, month: month)
        }
        let candidate = (try? report.get())?.reviewPurchase
        let adjusted = Result {
            if let candidate, candidate.id == setAside {
                return try SpendingTrends(snapshot: snapshot, today: today, currency: code,
                                          scope: scope, month: month, excluding: candidate.id)
            }
            return try report.get()
        }
        VStack(spacing: 0) {
            header
            ScrollView {
                switch adjusted {
                case .success(let data):
                    content(data, candidate: candidate)
                case .failure(let error):
                    Text(error.localizedDescription).padding(20)
                }
            }
            .id(scope)
            .onChange(of: scope) { setAside = nil }
            .onChange(of: month) { setAside = nil }
            .onChange(of: code) { setAside = nil }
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
                } else if case .success(let data) = adjusted {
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
                .font(.journal(.title2)).lineLimit(2).minimumScaleFactor(0.7)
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

    private func content(_ data: SpendingTrends, candidate: Purchase?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            monthPicker(data)
            if case .item(let category, let name, _) = scope, let rate = data.current.rate, let unit = data.unit {
                priceHeading(data, category: category, name: name, rate: rate, unit: unit)
            } else {
                hero(data)
            }
            if let candidate { review(data, purchase: candidate) }
            if scope == .all {
                let points = data.pace
                if !points.isEmpty { TrendPace(points: points, data: data) }
            }
            Divider().overlay(Color.journalRule)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(data.breakdown == nil ? "What changed" : "Why it changed").font(.journal(.title3)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(verbatim: "\(data.previous.caption) → \(data.current.caption)")
                    .foregroundStyle(Color.journalMuted).font(.caption).multilineTextAlignment(.trailing)
            }
            .frame(minHeight: 49)
            if data.current.end != data.selected.end, let paid = data.selected.paid {
                Text("\(data.selected.caption) total: \(code.journalAmount(paid)) \(code.code). Changes compare the same number of days in both months.")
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

    private func monthPicker(_ data: SpendingTrends) -> some View {
        Menu {
            ForEach(Array(data.months.indices.reversed()), id: \.self) { index in
                let period = data.months[index]
                Button {
                    month = index
                } label: {
                    if month == index { Label(period.heading, systemImage: "checkmark") }
                    else { Text(period.heading) }
                }
                .accessibilityIdentifier("trendMonth-\(period.start.prefix(7))")
            }
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: data.selected.heading).font(.journalMeta(.caption)).textCase(.uppercase)
                Image(systemName: "chevron.down").font(.caption2)
            }.frame(minHeight: 44)
        }
        .accessibilityIdentifier("trendPeriod")
    }

    private func priceHeading(_ data: SpendingTrends, category: ExpenseCategory, name: String,
                              rate: Decimal, unit: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Price book").font(.journalMeta(.caption2)).textCase(.uppercase)
                    .foregroundStyle(Color.journalBody)
                Text(verbatim: data.rateText(rate))
                    .font(.custom("EBGaramond-Medium", fixedSize: totalSize))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                Text(verbatim: "\(code.code) / \(unit)").font(.subheadline)
            }
            Spacer(minLength: 0)
            if !size.isAccessibilitySize {
                JournalEtching(category: category, item: name, size: 53)
                    .frame(width: 89, height: 89)
                    .overlay { Circle().stroke(Color.journalPending, lineWidth: 0.75) }
                    .overlay { Circle().inset(by: 5).stroke(Color.journalPending, style: StrokeStyle(lineWidth: 3, dash: [0.75, 3])) }
            }
        }
        .padding(.bottom, 16)
    }

    private func hero(_ data: SpendingTrends) -> some View {
        let period = data.selected
        let amount = data.delta.map { code.signedTrend($0) } ?? period.paid.map { code.journalAmount($0) } ?? "—"
        let compact = amount.count > 8 || size.isAccessibilitySize
        return Button { overlay = .receipts } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: data.delta == nil ? "Paid" : "vs \(data.previous.caption)")
                    .font(.journalMeta(.caption2)).textCase(.uppercase)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: amount)
                        .font(.custom("EBGaramond-Medium", fixedSize: totalSize))
                        .tracking(-1).lineLimit(1).minimumScaleFactor(0.4)
                    Text(code.code).font(.journalMeta(.caption)).fixedSize()
                }.monospacedDigit()
                if let paid = data.current.paid, let previous = data.previous.paid {
                    HStack(spacing: 4) {
                        Text(verbatim: "\(code.journalAmount(paid)) vs \(code.journalAmount(previous))")
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.accentColor)
                    }.font(.footnote)
                } else {
                    Text(verbatim: data.missingMessage).font(.footnote)
                }
            }
            .multilineTextAlignment(.leading)
            .shadow(color: .conversation, radius: 3)
            .frame(minHeight: 140)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                JournalLandscape().padding(.horizontal, -20).opacity(compact ? 0.18 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("View the payments behind this comparison")
        .accessibilityIdentifier("trendsTotal")
    }

    private func review(_ data: SpendingTrends, purchase: Purchase) -> some View {
        let excluded = setAside == purchase.id
        let remaining = (data.delta ?? 0) - (excluded ? 0 : purchase.amountMinor)
        let comparison = remaining == 0 ? "the same" :
            "\(code.journalAmount(abs(remaining))) \(code.code) \(remaining > 0 ? "higher" : "lower")"
        return VStack(alignment: .leading, spacing: 0) {
            Text(excluded ? "One payment set aside" : "One payment stands out")
                .font(.journal(.title3)).padding(.vertical, 12)
            Divider().overlay(Color.journalRule)
            HStack(spacing: 10) {
                JournalEtching(category: purchase.category)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: purchase.itemWithVariety).font(.callout)
                    Text(verbatim: dayLabel(purchase.paidDay, today: "") + " · " + purchase.category.title)
                        .foregroundStyle(Color.journalMuted).font(.footnote)
                }
                Spacer(minLength: 0)
                Text(verbatim: code.journalAmount(purchase.amountMinor)).font(.journal(.headline)).monospacedDigit()
            }.padding(.vertical, 10)
            Divider().overlay(Color.journalRule)
            Toggle("Set aside for comparison", isOn: Binding(get: { excluded }, set: { setAside = $0 ? purchase.id : nil }))
                .font(.subheadline).frame(minHeight: 48)
                .accessibilityIdentifier("setAsidePurchase")
            Text(verbatim: excluded ? "Your journal still includes this purchase." :
                 "Without it, spending would be \(comparison) compared with \(data.previous.caption).")
                .font(.journalItalic(.subheadline)).foregroundStyle(Color.journalBody)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.bottom, 15)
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
            HStack(spacing: 9) {
                if let category = target.category {
                    JournalEtching(category: category, item: target.title).foregroundStyle(Color.journalBody)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(verbatim: label).font(.callout).multilineTextAlignment(.leading)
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

private enum TrendMeasure { case paid, quantity, rate }

// MARK: - Why the total changed

private struct TrendComparison: View {
    let data: SpendingTrends
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: explanation)
                .font(.subheadline)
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
            if let split = data.breakdown {
                Text(verbatim: "Quantity effect: \(data.currency.signedTrend(split.usage)) · Unit cost effect: \(data.currency.signedTrend(split.cost)) \(data.currency.code)")
                    .trendNote()
            }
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
                    if let shop = purchase.shop { LabeledContent("Shop/Brand", value: shop) }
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

/// Both curves start on the first of the month and stop at the same civil day.
private struct TrendPace: View {
    let points: [SpendingTrends.PacePoint]
    let data: SpendingTrends
    @GestureState private var scrub: Int?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction

    private var active: Int { min(scrub ?? points.count - 1, points.count - 1) }

    var body: some View {
        let sample = points[active]
        VStack(spacing: 7) {
            Divider().overlay(Color.journalRule)
            HStack {
                Text("Pace").font(.journal(.title3))
                Spacer()
                Text("Through day \(sample.id)").font(.caption).foregroundStyle(Color.journalMuted)
            }
            GeometryReader { proxy in
                Canvas { context, size in draw(&context, size) }
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 4)
                        .updating($scrub) { value, index, _ in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let x = direction == .rightToLeft ? proxy.size.width - value.location.x : value.location.x
                            let fraction = min(1, max(0, (x - 10) / max(1, proxy.size.width - 20)))
                            index = Int((fraction * CGFloat(points.count - 1)).rounded())
                        })
            }.frame(height: 115)
            HStack {
                legend(data.current.shortMonth, sample.current, previous: false)
                Spacer()
                legend(data.previous.shortMonth, sample.previous, previous: true)
            }.font(.footnote).monospacedDigit()
        }
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trendPace")
    }

    private func legend(_ month: String, _ value: Int64, previous: Bool) -> some View {
        HStack(spacing: 5) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: 19, y: 1))
            }
            .stroke(previous ? Color.journalAccent : Color.daybookInk,
                    style: StrokeStyle(lineWidth: 1.6, dash: previous ? [4, 3] : []))
            .frame(width: 19, height: 2)
            Text(verbatim: month + " " + data.currency.journalAmount(value))
        }
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        guard let last = points.last else { return }
        let maxPaid = CGFloat(max(1, max(last.current, last.previous)))
        func position(_ i: Int, _ previous: Bool) -> CGPoint {
            let amount = previous ? points[i].previous : points[i].current
            let x = 10 + (size.width - 20) * CGFloat(i) / CGFloat(max(1, points.count - 1))
            return CGPoint(x: direction == .rightToLeft ? size.width - x : x,
                           y: size.height - 11 - CGFloat(amount) / maxPaid * (size.height - 23))
        }
        for previous in [false, true] {
            var path = Path()
            path.move(to: position(0, previous))
            for i in points.indices.dropFirst() {
                let a = position(i - 1, previous), b = position(i, previous)
                let mid = (a.x + b.x) / 2
                path.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
            if !previous {
                var fill = path
                fill.addLine(to: CGPoint(x: position(points.count - 1, false).x, y: size.height))
                fill.addLine(to: CGPoint(x: position(0, false).x, y: size.height))
                fill.closeSubpath()
                var ink = context
                ink.clip(to: fill)
                var marks = Path()
                for x in stride(from: CGFloat.zero, to: size.width + size.height, by: 4) {
                    marks.move(to: CGPoint(x: x, y: 0))
                    marks.addLine(to: CGPoint(x: x - size.height, y: size.height))
                }
                ink.stroke(marks, with: .color(.journalBody.opacity(0.32)), lineWidth: 0.65)
            }
            context.stroke(path, with: .color(previous ? Color.journalAccent : Color.daybookInk),
                           style: StrokeStyle(lineWidth: 1.7, lineCap: .round, dash: previous ? [4, 4] : []))
        }
        let pin = position(active, false)
        let disk = CGRect(x: pin.x - 7, y: pin.y - 7, width: 14, height: 14)
        if scheme == .dark {
            let phase = LunarPhase(day: String(data.current.start.prefix(8)) + String(format: "%02d", active + 1))
            context.fill(Path(ellipseIn: disk), with: .color(.conversation))
            context.fill(MoonPhaseShape(fraction: phase.fraction, waxing: phase.waxing).path(in: disk),
                         with: .color(.daybookInk))
            context.stroke(Path(ellipseIn: disk), with: .color(.daybookInk), lineWidth: 1)
        } else {
            context.fill(Path(ellipseIn: disk), with: .color(.journalAccent))
            context.stroke(Path(ellipseIn: disk), with: .color(.conversation), lineWidth: 1.5)
        }
    }
}
