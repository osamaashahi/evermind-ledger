import SwiftUI

/// All three sheets use the active ledger. A quote stays in the sheet's
/// local state until the person explicitly confirms a purchase.
struct PriceBook: View {
    let ledger: LedgerSession
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var destination: Destination?
    @State private var index: [LedgerPriceSeries] = []

    private enum Destination: Identifiable {
        case history(Purchase), compare(Purchase), record

        var id: String {
            switch self {
            case .history(let purchase): return "history-\(purchase.id)"
            case .compare(let purchase): return "compare-\(purchase.id)"
            case .record: return "record"
            }
        }
    }

    var body: some View {
        PriceBookPanel(title: "Price book") {
            FieldsScene()
            finder.padding(.top, -23)
            if ledger.snapshot != nil {
                let term = ItemName.key(search)
                results(term.isEmpty ? index : index.filter { $0.matches(term) })
            }
            Button { destination = .record } label: {
                Label("Record a purchase", systemImage: "plus")
            }
            .buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("priceBookRecord")
            .disabled(ledger.isBusy || ledger.snapshot == nil)
            .padding(.top, 12)
            Text("Add a quantity to compare prices. Purchases are grouped by item, variety, currency and compatible units.")
                .font(.footnote)
                .foregroundStyle(Color.journalBody)
                .padding(.top, 12)
        }
        .onChange(of: ledger.version, initial: true) { _, _ in
            index = ledger.snapshot.map { LedgerPriceSeries.groups(in: $0) } ?? []
        }
        .sheet(item: $destination) { route in
            switch route {
            case .history(let purchase): PriceHistory(ledger: ledger, purchase: purchase)
            case .compare(let purchase): ComparePrice(ledger: ledger, purchase: purchase)
            case .record: DaybookExpenseSheet(ledger: ledger)
            }
        }
    }

    private var finder: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.journalMuted).accessibilityHidden(true)
            TextField("Find an item", text: $search, prompt: Text("Find an item").foregroundColor(.journalMuted))
                .focused($searching)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("priceBookSearch")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .foregroundStyle(Color.journalBody)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, search.isEmpty ? 14 : 0)
        .frame(minHeight: 48)
        .ledgerInput(focused: searching, inset: 0)
        .shadow(color: .black.opacity(0.09), radius: 12, y: 8)
    }

    @ViewBuilder
    private func results(_ groups: [LedgerPriceSeries]) -> some View {
        let currencies = Set(groups.map(\.id.currency))
        let common = currencies.count == 1 ? currencies.first : nil
        HStack(alignment: .firstTextBaseline) {
            Text("Last paid").font(.journal(.title2)).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(common.map { "\($0.code) per unit" } ?? "Price per unit")
                .font(.caption).foregroundStyle(Color.journalBody)
                .multilineTextAlignment(.trailing)
        }
        .padding(.top, 24).padding(.bottom, 12)
        if let first = groups.first {
            VStack(spacing: 0) {
                priceRow(first, showCurrency: common == nil)
                Divider().overlay(Color.journalRule)
                Button {
                    destination = .compare(first.latest.purchase)
                } label: {
                    HStack {
                        Text("Compare a new price")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(Color.accentColor)
                .accessibilityHint("Compare a price for \(first.latest.purchase.itemWithVariety)")
                .accessibilityIdentifier("priceBookCompare")
            }
            .padding(.horizontal, 16)
            .ledgerPanel()
            LazyVStack(spacing: 0) {
                ForEach(groups.dropFirst()) { group in
                    priceRow(group, showCurrency: common == nil)
                    if group.id != groups.last?.id { Divider().overlay(Color.journalRule) }
                }
            }
        } else {
            Text(ItemName.key(search).isEmpty
                 ? "Add a quantity like \(LedgerQuantity.examples()) to start comparing prices."
                 : "No measured purchases match that name.")
                .foregroundStyle(Color.journalBody)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 18)
        }
    }

    private func priceRow(_ group: LedgerPriceSeries, showCurrency: Bool) -> some View {
        let current = group.latest
        let shopCount = group.latestByShop.count
        let details = [current.purchase.shop, priceDay(current.purchase), localizedQuantity(current.purchase.quantity)]
            .compactMap { $0 }.joined(separator: " · ")
        let name = VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: current.purchase.itemWithVariety).font(.journal(.body))
            Text(verbatim: details)
                .font(.caption).foregroundStyle(Color.journalBody)
        }
        let price = VStack(alignment: .trailing, spacing: 4) {
            Text(current.price.bookLabel(showCurrency: showCurrency)).font(.subheadline.weight(.semibold))
            Text(shopCount > 1 ? "\(shopCount) shops" : change(group))
                .font(.caption).foregroundStyle(Color.journalBody)
        }
        .monospacedDigit()
        return Button {
            destination = .history(current.purchase)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.fixedSize()
                    Spacer(minLength: 0)
                    if group.records.count > 1 && shopCount < 2 { PriceTrace(group: group) }
                    price.fixedSize()
                }
                HStack {
                    name.fixedSize()
                    Spacer(minLength: 4)
                    price.fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    name
                    price.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open price history")
        .accessibilityIdentifier("priceBookItem-\(current.purchase.id)")
    }

    private func change(_ group: LedgerPriceSeries) -> String {
        let current = group.latest.price
        guard let previous = group.records.dropFirst().first?.price,
              let delta = current.difference(from: previous) else { return "First purchase" }
        if delta == 0 { return "Same price" }
        let value = current.formatted(delta.magnitude, compact: true)
        return "\(delta > 0 ? "+" : "−")\(value) / \(current.per)"
    }
}

struct PriceHistory: View {
    let ledger: LedgerSession
    let purchase: Purchase
    @State private var comparing: Purchase?
    @State private var inspecting: Purchase?

    static func series(for purchase: Purchase, in snapshot: LedgerSnapshot?) -> LedgerPriceSeries? {
        guard let snapshot, let key = purchase.priceSeriesKey else { return nil }
        return LedgerPriceSeries.groups(in: snapshot).first { $0.id == key }
    }

    @Environment(\.dismiss) private var dismiss

    private var current: Purchase? {
        ledger.snapshot?.purchases.first { $0.id == purchase.id }
    }

    var body: some View {
        PriceBookPanel(title: current?.item ?? purchase.item) {
            if let current, let series = Self.series(for: current, in: ledger.snapshot) {
                let latest = series.latest
                if series.latestByShop.count < 2 {
                    PriceReference(purchase: latest.purchase, price: latest.price, latest: true)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .ledgerPanel()
                } else if let variety = latest.purchase.variety {
                    Text(verbatim: variety).font(.journal(.body))
                }
                Button("Compare a new price") { comparing = latest.purchase }
                    .buttonStyle(LedgerButtonStyle())
                    .padding(.top, 16)
                PriceRecords(series: series) { inspecting = $0 }
            } else {
                Text("There are no matching purchases in your journal.").foregroundStyle(Color.journalBody)
            }
        }
        .sheet(item: $comparing) { ComparePrice(ledger: ledger, purchase: $0) }
        .sheet(item: $inspecting, onDismiss: {
            if current?.unitPrice == nil { dismiss() }
        }) { DaybookExpenseSheet(ledger: ledger, purchase: $0) }
    }
}

struct PriceRecords: View {
    let series: LedgerPriceSeries
    var inspect: ((Purchase) -> Void)?

    var body: some View {
        let shops = series.latestByShop
        if shops.count > 1 {
            section("Last paid by shop", records: shops)
            let shown = Set(shops.map(\.id))
            let rest = series.records.filter { !shown.contains($0.id) }
            if !rest.isEmpty { section("Other purchases", records: rest) }
        } else {
            section("Price history", records: series.records)
        }
    }

    @ViewBuilder
    private func section(_ title: String, records: [LedgerPriceSeries.Record]) -> some View {
        Text("\(title) · \(series.id.currency.code) / \(series.id.per)")
            .font(.journalMeta(.footnote))
            .foregroundStyle(Color.journalBody)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 26)
        LazyVStack(spacing: 0) {
            ForEach(records) { record in
                if let inspect {
                    Button { inspect(record.purchase) } label: { historyRow(record) }
                        .buttonStyle(.plain)
                        .accessibilityHint("View the journal entry")
                        .accessibilityIdentifier("priceHistoryRow-\(record.id)")
                } else {
                    historyRow(record)
                }
                Divider().overlay(Color.journalRule)
            }
        }
    }

    private func historyRow(_ row: LedgerPriceSeries.Record) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                let day = priceDay(row.purchase, year: true)
                Text(verbatim: row.purchase.shop ?? day).font(.journal(.body))
                let prefix = row.purchase.shop == nil ? "" : day + " · "
                Text("\(prefix)\(row.purchase.price) for \(localizedQuantity(row.purchase.quantity))")
                    .font(.footnote).foregroundStyle(Color.journalBody)
            }
            Spacer()
            Text(row.price.formatted(row.price.minorPerUnit, compact: true))
                .fontWeight(.semibold).monospacedDigit().layoutPriority(1)
            if inspect != nil {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.journalBody)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

struct ComparePrice: View {
    let ledger: LedgerSession
    let purchase: Purchase
    private let readOnly: Bool
    private let format: AmountFormat
    @State private var amount: String
    @State private var count: String
    @State private var unit: String
    @State private var shop: String
    @State private var operationID = UUID()
    @State private var day = PurchaseDay.key(.now)
    @State private var saving = false
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss
    @State private var current: LedgerPriceSeries?
    @FocusState private var editing: EntryField?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(ledger: LedgerSession, purchase: Purchase, offer: PurchaseDraft? = nil, readOnly: Bool = false) {
        self.readOnly = readOnly
        self.ledger = ledger
        self.purchase = purchase
        let price = purchase.unitPrice
        let offered = offer?.quantity.flatMap(LedgerQuantity.parse)
        let matching: Bool
        if let offer, let offered {
            let key = LedgerPriceSeries.Key(name: offer.item, currency: purchase.currency, per: offered.per, variety: offer.variety)
            matching = purchase.priceSeriesKey == key
        } else {
            matching = false
        }
        let size = matching ? offered : price?.quantity
        let format = matching ? offer?.format ?? AmountFormat() : AmountFormat()
        self.format = format
        _amount = State(initialValue: matching ? offer?.amount ?? "" : "")
        _count = State(initialValue: size?.count.replacingOccurrences(of: ".", with: format.decimalSeparator) ?? "")
        _unit = State(initialValue: size?.unit ?? "")
        // A quote is often from a different shop. Never carry the reference
        // shop over to a new purchase without the user's input.
        _shop = State(initialValue: matching ? offer?.shop ?? "" : "")
    }

    var body: some View {
        PriceBookPanel(title: "Compare \(purchase.item)") {
            FieldsScene()
            if let reference = purchase.unitPrice, let snapshot = ledger.snapshot {
                PriceReference(purchase: purchase, price: reference, latest: current?.latest.purchase == purchase)
                    .padding(.top, 12)
                offerFields(reference.quantity.compatibleUnits)
                verdict(reference: reference, canSave: snapshot.currency == purchase.currency && current != nil)
            } else {
                Text("A purchase with a price and quantity is needed to compare.")
                    .foregroundStyle(Color.journalBody)
            }
            Button(readOnly ? "Done" : "Close without saving") { dismiss() }
                .foregroundStyle(Color.accentColor)
                .font(.footnote.weight(.medium))
                .underline()
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.top, 8)
        }
        .onChange(of: ledger.version, initial: true) { _, _ in
            current = ledger.snapshot.flatMap { snapshot in
                LedgerPriceSeries.groups(in: snapshot).first { group in
                    group.records.contains { $0.purchase == purchase }
                }
            }
        }
        .onChange(of: [amount, count, unit, shop]) { _, _ in
            operationID = UUID()
            day = PurchaseDay.key(.now)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = nil }.accessibilityIdentifier("finishTyping")
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(645), .large])
        .interactiveDismissDisabled(saving)
        .disabled(saving)
        .alert("Couldn’t save purchase", isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(notice ?? "") }
    }

    private func offerFields(_ choices: [String]) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 9))
        return layout {
            numberField("Price (\(purchase.currency.code))", text: $amount, field: .amount)
            numberField("Quantity", text: $count, field: .quantity)
            VStack(alignment: .leading, spacing: 6) {
                LedgerFieldLabel(title: "Unit")
                Picker("Unit", selection: $unit) {
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("offerUnit")
                .tint(Color.daybookInk)
                .frame(minWidth: 82)
                .ledgerInput(inset: 0)
            }
        }
        .padding(.top, 20)
    }

    private func numberField(_ name: String, text: Binding<String>, field: EntryField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LedgerFieldLabel(title: name)
            TextField(name, text: text, prompt: Text("0").foregroundColor(.journalMuted))
                .keyboardType(.decimalPad)
                .focused($editing, equals: field)
                .monospacedDigit()
                .accessibilityLabel(name)
                .accessibilityIdentifier(field == .amount ? "offerAmount" : "offerQuantity")
                .ledgerInput(focused: editing == field)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded {
                    if editing != field { editing = field }
                })
                .id(field)
        }
    }

    @ViewBuilder
    private func verdict(reference: LedgerUnitPrice, canSave: Bool) -> some View {
        let quantity = LedgerQuantity.parse("\(count) \(unit)", decimalSeparator: format.decimalSeparator)
        let parsed = Result { try format.minorUnits(amount, currency: purchase.currency) }
        let minor = try? parsed.get()
        let proposed = minor.flatMap { quantity?.unitPrice(amountMinor: $0, currency: purchase.currency) }
        VStack(alignment: .leading, spacing: 6) {
            if let proposed, let change = proposed.difference(from: reference) {
                Text("New unit price").font(.footnote)
                Text(proposed.bookLabel(showCurrency: true))
                    .font(.title2.weight(.semibold)).foregroundStyle(Color.accentColor)
                    .monospacedDigit()
                if change == 0 {
                    Text("Same unit price.").font(.footnote)
                } else {
                    let difference = proposed.formatted(change.magnitude, compact: true)
                    Text("\(purchase.currency.code) \(difference) \(change > 0 ? "more" : "less") per \(reference.per) than on \(priceDay(purchase)).")
                        .font(.footnote)
                }
            } else if case .failure(let problem) = parsed, !amount.isEmpty {
                Text(problem.localizedDescription).font(.footnote)
            } else if quantity == nil, !count.isEmpty {
                Text("Use a positive quantity with up to nine digits and six decimal places.").font(.footnote)
            } else {
                Text("Enter a positive price and quantity to compare.").font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(17)
        .ledgerPanel()
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("priceVerdict")
        if canSave && !readOnly {
            HStack {
                Text("Shop").font(.subheadline.weight(.medium))
                TextField("Optional", text: $shop)
                    .multilineTextAlignment(.trailing)
                    .focused($editing, equals: .shop)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { editing = nil }
                    .accessibilityLabel("Shop")
                    .accessibilityIdentifier("offerShop")
            }
            .ledgerInput(focused: editing == .shop)
            .padding(.bottom, 12)
            Button {
                editing = nil
                guard let proposed else { return }
                save(PurchaseDraft(id: operationID, item: purchase.item, amount: amount,
                                   format: format, paidDay: day, quantity: proposed.quantity.label,
                                   shop: PurchaseDraft.trimmedLabel(shop), variety: purchase.variety))
            } label: {
                if let minor {
                    Text("Save purchase · \(purchase.currency.code) \(purchase.currency.formatted(minor))")
                } else {
                    Text("Save purchase")
                }
            }
            .buttonStyle(LedgerButtonStyle())
            .disabled(ledger.isBusy || proposed?.difference(from: reference) == nil)
            .accessibilityIdentifier("savePriceOffer")
        } else if !readOnly {
            Text("Only a current purchase in your default currency can be used to record a new price.")
                .font(.footnote).foregroundStyle(Color.journalBody)
        }
    }

    private func save(_ draft: PurchaseDraft) {
        guard !saving, !ledger.isBusy else { return }
        saving = true
        Task {
            defer { saving = false }
            guard let snapshot = ledger.snapshot, snapshot.currency == purchase.currency,
                  snapshot.purchases.contains(purchase) else {
                notice = "The original purchase or currency changed. Reopen the price book."
                return
            }
            do {
                try await ledger.apply(.add(draft))
                dismiss()
            } catch {
                notice = error.localizedDescription
            }
        }
    }
}

private struct PriceBookPanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            DaybookSheetTitle(title: title)
                .padding(.horizontal, 20).padding(.top, 13).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 20).padding(.bottom, 26)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.daybookInk)
        .presentationBackground(Color.conversation)
        .presentationCornerRadius(25)
        .modifier(PrivacyCover())
    }
}

private struct FieldsScene: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let fields = Image("Fields").resizable().scaledToFit()
        Group {
            if colorScheme == .dark {
                fields.saturation(0).colorInvert().contrast(1.12)
                    .colorMultiply(Color.journalAction)
                    .opacity(0.87)
                    .blendMode(.screen)
            } else {
                fields.hueRotation(.degrees(-40)).saturation(0.64)
                    .blendMode(.multiply)
            }
        }
        // Isolate the blend against the sheet itself, including in a nested sheet.
        .background(Color.conversation)
        .compositingGroup()
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.12),
            .init(color: .black, location: 0.90),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom))
        .padding(.horizontal, -20)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct PriceReference: View {
    let purchase: Purchase
    let price: LedgerUnitPrice
    let latest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let details = [purchase.variety, purchase.shop, priceDay(purchase)].compactMap { $0 }.joined(separator: " · ")
            Text("\(latest ? "Last paid" : "You paid") · \(details)")
                .font(.footnote).foregroundStyle(Color.journalBody)
            Text(price.bookLabel(showCurrency: true))
                .font(.title2.weight(.semibold)).monospacedDigit()
            Text("\(purchase.price) for \(localizedQuantity(purchase.quantity))")
                .font(.footnote).foregroundStyle(Color.journalBody)
        }
    }
}

private extension LedgerUnitPrice {
    func bookLabel(showCurrency: Bool) -> String {
        let number = formatted(minorPerUnit, compact: true)
        return showCurrency ? "\(number) \(currency.code) / \(per)" : "\(number) / \(per)"
    }
}

private func priceDay(_ purchase: Purchase, year: Bool = false) -> String {
    guard let date = PurchaseDay.date(purchase.paidDay) else { return purchase.paidDay }
    let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
    return date.formatted(year || purchase.paidDay.prefix(4) != PurchaseDay.key(.now).prefix(4) ? style.year() : style)
}

private struct PriceTrace: View {
    let group: LedgerPriceSeries

    var body: some View {
        let values = group.records.prefix(9).reversed().map { $0.price.minorPerUnit }
        Canvas { context, size in
            guard let low = values.min(), let high = values.max(), values.count > 1 else { return }
            var line = Path()
            var end = CGPoint.zero
            for (index, value) in values.enumerated() {
                let fraction = high == low ? 0.5 : NSDecimalNumber(decimal: (value - low) / (high - low)).doubleValue
                end = CGPoint(x: 3 + (size.width - 6) * CGFloat(index) / CGFloat(values.count - 1),
                              y: 5 + (size.height - 10) * (1 - CGFloat(fraction)))
                if index == 0 { line.move(to: end) } else { line.addLine(to: end) }
            }
            let ink = GraphicsContext.Shading.color(Color.journalAccent)
            context.stroke(line, with: ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)), with: ink)
        }
        .frame(width: 67, height: 28)
        .accessibilityHidden(true)
    }
}
