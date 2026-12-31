import SwiftUI

/// All three sheets use the active ledger. A quote stays in the sheet's
/// local state until the person explicitly confirms a purchase.
struct PriceBook: View {
    let ledger: LedgerSession
    @State private var search = ""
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
            finder.padding(.top, -21)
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
            Text("Only purchases with quantities appear here. Tap an item to see the prices you paid.")
                .font(.footnote)
                .foregroundStyle(.secondary)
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
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Find an item", text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("priceBookSearch")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, search.isEmpty ? 14 : 0)
        .frame(minHeight: 48)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.06), radius: 9, y: 5)
    }

    @ViewBuilder
    private func results(_ groups: [LedgerPriceSeries]) -> some View {
        let currencies = Set(groups.map(\.id.currency))
        let common = currencies.count == 1 ? currencies.first : nil
        HStack(alignment: .firstTextBaseline) {
            Text("Last paid").font(.journal(.title2)).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(common.map { "\($0.code) per unit" } ?? "Price per unit")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.top, 24).padding(.bottom, 12)
        if let first = groups.first {
            VStack(spacing: 0) {
                priceRow(first, showCurrency: common == nil)
                Divider()
                Button {
                    destination = .compare(first.latest.purchase)
                } label: {
                    HStack {
                        Text("Compare a new price")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(Color.accentColor)
                .accessibilityHint("Compare a price for \(first.latest.purchase.item)")
                .accessibilityIdentifier("priceBookCompare")
            }
            .padding(.horizontal, 15)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 17))
            .overlay {
                RoundedRectangle(cornerRadius: 17).stroke(Color.secondary.opacity(0.25))
                    .allowsHitTesting(false)
            }
            LazyVStack(spacing: 0) {
                ForEach(groups.dropFirst()) { group in
                    priceRow(group, showCurrency: common == nil)
                    if group.id != groups.last?.id { Divider() }
                }
            }
        } else {
            Text(ItemName.key(search).isEmpty
                 ? "Add a quantity like 1 L or 500 g to start comparing prices."
                 : "No measured purchases match that name.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 18)
        }
    }

    private func priceRow(_ group: LedgerPriceSeries, showCurrency: Bool) -> some View {
        let current = group.latest
        let name = VStack(alignment: .leading, spacing: 4) {
            Text(current.purchase.item).font(.body.weight(.medium))
            Text("\(priceDay(current.purchase)) · \(localizedQuantity(current.purchase.quantity))")
                .font(.caption).foregroundStyle(.secondary)
        }
        let price = VStack(alignment: .trailing, spacing: 4) {
            Text(current.price.bookLabel(showCurrency: showCurrency)).font(.subheadline.weight(.semibold))
            Text(change(group)).font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        return Button {
            destination = .history(current.purchase)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.fixedSize()
                    Spacer(minLength: 0)
                    if group.records.count > 1 { PriceTrace(group: group) }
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

    private var series: LedgerPriceSeries? {
        guard let snapshot = ledger.snapshot, let price = purchase.unitPrice else { return nil }
        let key = LedgerPriceSeries.Key(name: ItemName.identity(purchase.item),
                                        currency: price.currency, per: price.per)
        return LedgerPriceSeries.groups(in: snapshot).first { $0.id == key }
    }

    var body: some View {
        PriceBookPanel(title: purchase.item) {
            if let series {
                let latest = series.latest
                PriceReference(purchase: latest.purchase, price: latest.price, latest: true)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 18))
                Button("Compare a new price") { comparing = latest.purchase }
                    .buttonStyle(LedgerButtonStyle())
                    .padding(.top, 16)
                Text("Price history · \(series.id.currency.code) / \(series.id.per)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 26)
                LazyVStack(spacing: 0) {
                    ForEach(series.records) { record in
                        historyRow(record)
                        Divider()
                    }
                }
                Text("Only purchases of this item with comparable quantities and the same currency appear here.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.top, 14)
            } else {
                Text("There are no matching purchases in your journal.").foregroundStyle(.secondary)
            }
        }
        .sheet(item: $comparing) { ComparePrice(ledger: ledger, purchase: $0) }
        .sheet(item: $inspecting) { DaybookExpenseSheet(ledger: ledger, purchase: $0) }
    }

    private func historyRow(_ row: LedgerPriceSeries.Record) -> some View {
        Button {
            inspecting = row.purchase
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(priceDay(row.purchase, year: true)).fontWeight(.medium)
                    Text("\(row.purchase.price) for \(localizedQuantity(row.purchase.quantity))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(row.price.formatted(row.price.minorPerUnit, compact: true))
                    .fontWeight(.semibold).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("View the journal entry")
    }
}

struct ComparePrice: View {
    let ledger: LedgerSession
    let purchase: Purchase
    private let format: AmountFormat
    @State private var amount: String
    @State private var count: String
    @State private var unit: String
    @State private var confirming: PurchaseDraft?
    @State private var operationID = UUID()
    @State private var day = PurchaseDay.key(.now)
    @State private var saving = false
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss
    @State private var current: LedgerPriceSeries?
    @FocusState private var editing: EntryField?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(ledger: LedgerSession, purchase: Purchase, offer: PurchaseDraft? = nil) {
        self.ledger = ledger
        self.purchase = purchase
        let price = purchase.unitPrice
        let offered = offer?.quantity.flatMap(LedgerQuantity.parse)
        let matching = offer.map { ItemName.identity($0.item) == ItemName.identity(purchase.item) } == true
            && offered?.per == price?.per && offered != nil
        let size = matching ? offered : price?.quantity
        let format = matching ? offer?.format ?? AmountFormat() : AmountFormat()
        self.format = format
        _amount = State(initialValue: matching ? offer?.amount ?? "" : "")
        _count = State(initialValue: size?.count.replacingOccurrences(of: ".", with: format.decimalSeparator) ?? "")
        _unit = State(initialValue: size?.unit ?? "")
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
                    .foregroundStyle(.secondary)
            }
            Button("Close without saving") { dismiss() }
                .foregroundStyle(Color.accentColor)
                .font(.subheadline.weight(.medium))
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
        .onChange(of: [amount, count, unit]) { _, _ in
            operationID = UUID()
            day = PurchaseDay.key(.now)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = nil }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(645), .large])
        .interactiveDismissDisabled(saving)
        .disabled(saving)
        .confirmationDialog("Record this purchase?", isPresented: Binding(
            get: { confirming != nil }, set: { if !$0 { confirming = nil } }
        ), titleVisibility: .visible, presenting: confirming) { draft in
            Button("Save purchase") { save(draft) }
            Button("Cancel", role: .cancel) {}
        } message: { draft in
            Text("\(purchase.item) · \(localizedQuantity(draft.quantity)) for \(purchase.currency.code) \(draft.amount) on \(draft.paidDay).")
        }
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
                Text("Unit").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Picker("Unit", selection: $unit) {
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("offerUnit")
                .frame(minWidth: 82, minHeight: 48)
                .background(Color.paper, in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13).stroke(Color.secondary.opacity(0.27))
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(.top, 20)
    }

    private func numberField(_ name: String, text: Binding<String>, field: EntryField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .focused($editing, equals: field)
                .monospacedDigit()
                .padding(.horizontal, 11)
                .frame(minHeight: 48)
                .background(Color.paper, in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13)
                        .stroke(editing == field ? Color.accentColor : Color.secondary.opacity(0.27),
                                lineWidth: editing == field ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel(name)
                .accessibilityIdentifier(field == .amount ? "offerAmount" : "offerQuantity")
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
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 17))
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("priceVerdict")
        if canSave {
            Button {
                editing = nil
                guard let proposed else { return }
                confirming = PurchaseDraft(id: operationID, item: purchase.item, amount: amount,
                                           format: format, paidDay: day, quantity: proposed.quantity.label)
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
        } else {
            Text("Only a current purchase in your default currency can be used to record a new price.")
                .font(.footnote).foregroundStyle(.secondary)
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
        .presentationCornerRadius(30)
        .modifier(PrivacyCover())
    }
}

private struct FieldsScene: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("Fields").resizable().scaledToFit()
            .opacity(colorScheme == .dark ? 0.75 : 1)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                         .init(color: .black, location: 0.25),
                                         .init(color: .black, location: 0.83),
                                         .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, -20)
            .accessibilityHidden(true)
    }
}

private struct PriceReference: View {
    let purchase: Purchase
    let price: LedgerUnitPrice
    let latest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(latest ? "Last paid" : "You paid") · \(priceDay(purchase))")
                .font(.footnote).foregroundStyle(.secondary)
            Text(price.bookLabel(showCurrency: true))
                .font(.title.weight(.semibold)).monospacedDigit()
            Text("\(purchase.price) for \(localizedQuantity(purchase.quantity))")
                .font(.footnote).foregroundStyle(.secondary)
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
    let style = Date.FormatStyle.dateTime.locale(Locale(identifier: "en_US")).month(.abbreviated).day()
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
            let ink = GraphicsContext.Shading.color(Color.accentColor)
            context.stroke(line, with: ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)), with: ink)
        }
        .frame(width: 67, height: 28)
        .accessibilityHidden(true)
    }
}
