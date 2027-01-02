import SwiftUI

enum EntryField: Hashable { case item, amount, quantity, shop, variety }

struct EntryFields {
    private(set) var operationID = UUID()
    private(set) var format = AmountFormat()
    var categoryOverride: ExpenseCategory? {
        didSet { if categoryOverride != oldValue { operationID = UUID() } }
    }
    var item = "" { didSet { if item != oldValue { operationID = UUID() } } }
    var amount = "" {
        didSet {
            if amount != oldValue { operationID = UUID() }
            if oldValue.isEmpty { format = AmountFormat() }
        }
    }
    var quantity = "" { didSet { if quantity != oldValue { operationID = UUID() } } }
    var shop = "" { didSet { if shop != oldValue { operationID = UUID() } } }
    var variety = "" { didSet { if variety != oldValue { operationID = UUID() } } }
    var day = PurchaseDay.key(Date()) { didSet { if day != oldValue { operationID = UUID() } } }

    init(purchase: Purchase?, day: String?) {
        item = purchase?.item ?? ""
        categoryOverride = purchase?.categoryOverride
        if let purchase { amount = purchase.currency.editable(purchase.amountMinor) }
        quantity = localizedQuantity(purchase?.quantity)
        shop = purchase?.shop ?? ""
        variety = purchase?.variety ?? ""
        self.day = purchase?.paidDay ?? day ?? PurchaseDay.key(Date())
    }

    func draft() throws -> PurchaseDraft {
        let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = try canonicalQuantity(quantity, item: name)
        let shop = PurchaseDraft.trimmedLabel(self.shop)
        let variety = PurchaseDraft.trimmedLabel(self.variety)
        try PurchaseDraft.validateItem(name, quantity: value, shop: shop, variety: variety)
        return PurchaseDraft(id: operationID, item: name, amount: amount.trimmingCharacters(in: .whitespaces),
                             format: format, paidDay: day, quantity: value, categoryOverride: categoryOverride,
                             shop: shop, variety: variety)
    }
}

func localizedQuantity(_ value: String?) -> String {
    (value ?? "").replacingOccurrences(of: ".", with: AmountFormat().decimalSeparator)
}

func quantityTitle(for item: String) -> String {
    LedgerQuantity.isElectricity(item) ? "Quantity (e.g. kWh)" : "Quantity"
}

func quantityPrompt(for item: String) -> String {
    LedgerQuantity.isElectricity(item) ? "e.g. 433 kWh" : "e.g. 6, \(LedgerQuantity.examples())"
}

func canonicalQuantity(_ text: String, item: String) throws -> String? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.isEmpty { return nil }
    guard let result = LedgerQuantity.entered(value, decimalSeparator: AmountFormat().decimalSeparator, item: item) else {
        throw EntryError.invalidQuantity
    }
    return result.label
}

extension Purchase {
    var price: String { "\(currency.code) \(currency.formatted(amountMinor))" }
}

func dayLabel(_ key: String, today: String) -> String {
    if key == today { return "Today" }
    guard let date = PurchaseDay.date(key) else { return key }
    return date.formatted(.dateTime.day().month(.abbreviated).year())
}

struct LedgerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.journalOnAction)
            .multilineTextAlignment(.center)
            .padding(.vertical, 11).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Color.journalAction, in: RoundedRectangle(cornerRadius: 10))
            .opacity(!enabled ? 0.55 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

// Shared by the entry, review and price sheets. Keep the focus outline
// outside the field so the insertion point and text never shift.
extension View {
    func ledgerPanel(border: Color = .journalRule) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return background(Color.paper, in: shape)
            .overlay { shape.strokeBorder(border).allowsHitTesting(false) }
    }

    func ledgerInput(focused: Bool = false, inset: CGFloat = 11) -> some View {
        foregroundStyle(Color.daybookInk)
            .padding(.horizontal, inset)
            .frame(minHeight: 46)
            .ledgerPanel(border: .journalLeader)
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 12)
                        .inset(by: -3)
                        .stroke(Color.accentColor, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
    }

    func ledgerSectionLabel(_ color: Color = .journalBody) -> some View {
        font(.journalMeta(.caption))
            .tracking(0.7).textCase(.uppercase)
            .foregroundStyle(color)
    }

    func ledgerRows() -> some View {
        listRowBackground(Color.paper)
            .listRowSeparatorTint(Color.journalRule)
    }

    func ledgerList(_ title: String) -> some View {
        scrollContentBackground(.hidden)
            .background(Color.conversation)
            .foregroundStyle(Color.daybookInk, Color.journalBody)
            .tint(Color.accentColor)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.conversation, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.journal(.title2))
                        .foregroundStyle(Color.daybookInk)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

struct LedgerFieldLabel: View {
    let title: String
    var optional = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title).font(.caption.weight(.semibold))
            if optional { Text("Optional").font(.caption2).foregroundStyle(Color.journalMuted) }
        }
        .foregroundStyle(Color.journalBody)
    }
}

/// Reuse these inputs when recording, editing, or pricing a pending purchase.
struct PurchaseLabelFields: View {
    @Binding var shop: String
    @Binding var variety: String
    let focus: FocusState<EntryField?>.Binding
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
        layout {
            field("Shop/Brand", prompt: "Shop or brand", value: $shop, key: .shop)
            field("Variety", prompt: "Type or style", value: $variety, key: .variety)
        }
    }

    private func field(_ title: String, prompt: String, value: Binding<String>, key: EntryField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LedgerFieldLabel(title: title, optional: true)
            TextField(prompt, text: value, prompt: Text(prompt).foregroundColor(.journalMuted))
                .focused(focus, equals: key)
                .autocorrectionDisabled()
                .submitLabel(key == .shop ? .next : .done)
                .onSubmit { focus.wrappedValue = key == .shop ? .variety : nil }
                .accessibilityLabel(title)
                .accessibilityIdentifier(key == .shop ? "shopInput" : "varietyInput")
                .ledgerInput(focused: focus.wrappedValue == key)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { focus.wrappedValue = key })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DaybookExpenseSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase?
    private let didSubmit: (() -> Void)?
    @State private var suggestions: JournalSuggestions?
    @State private var shops: [String] = []
    @State private var labelsExpanded = false
    @State private var input: EntryFields
    @State private var saving = false
    @State private var failure: String?
    @State private var datePicker = false
    @State private var previous: Purchase?
    @State private var hasOtherPurchases = false
    @State private var route: Route?
    @FocusState private var focus: EntryField?
    @Environment(\.dismiss) private var dismiss

    private enum Route: String, Identifiable {
        case history, changes, trends, currency
        var id: String { rawValue }
    }

    init(ledger: LedgerSession, purchase: Purchase? = nil, day: String? = nil,
         suggestedItem: String? = nil, didSubmit: (() -> Void)? = nil) {
        self.ledger = ledger
        self.purchase = purchase
        self.didSubmit = didSubmit
        var fields = EntryFields(purchase: purchase, day: day)
        if let suggestedItem { fields.item = suggestedItem }
        _input = State(initialValue: fields)
    }

    private var currency: LedgerCurrency? { purchase?.currency ?? ledger.entryCurrency() }
    private var pending: Bool { input.amount.trimmingCharacters(in: .whitespaces).isEmpty }
    private var unchanged: Bool {
        guard let purchase, let draft = try? input.draft(),
              purchase.categoryOverride == draft.categoryOverride,
              purchase.shop == draft.shop, purchase.variety == draft.variety else { return false }
        return draft.item == purchase.item && draft.quantity == purchase.quantity &&
            draft.paidDay == purchase.paidDay && (try? draft.minorUnits(in: purchase.currency)) == purchase.amountMinor
    }

    private var title: String {
        if purchase != nil { return "Save changes" }
        if input.item.isEmpty { return "Save expense" }
        if pending { return "Save as pending" }
        return currency == nil ? "Continue to currency" : "Save expense"
    }

    private var matchingShops: [String] {
        let prefix = ItemName.key(input.shop)
        return Array(shops.lazy.filter {
            let name = ItemName.key($0)
            return name != prefix && (prefix.isEmpty || name.hasPrefix(prefix))
        }.prefix(5))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DaybookSheetTitle(title: purchase == nil ? "New expense" : "Expense details")
                if let purchase {
                    PurchaseComparison(purchase: purchase, previous: previous,
                                       hasOtherPurchases: hasOtherPurchases, unchanged: unchanged,
                                       showPrices: { focus = nil; route = .history },
                                       showTrends: { focus = nil; route = .trends })
                }
                inputs
                if let purchase, let draft = try? input.draft(),
                   let newAmount = try? draft.minorUnits(in: purchase.currency), newAmount != purchase.amountMinor {
                    original(purchase, updatedAmount: newAmount)
                }
                Button(title, action: commit)
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityIdentifier(purchase == nil ? "addExpense" : "applyEdit")
                    .disabled(input.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (purchase != nil && pending) || unchanged)
                if let purchase { details(purchase) }
                else {
                    Text("Leave the amount blank to add a price later.")
                        .font(.footnote).foregroundStyle(Color.journalMuted)
                }
            }
            .padding(.horizontal, 21).padding(.top, 13).padding(.bottom, 25)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focus == .item, let choices = suggestions?.matches(input.item), !choices.isEmpty {
                    JournalSuggestionsBar(matches: choices) { name in
                        input.item = name
                        focus = .amount
                    }
                } else if focus == .shop {
                    let choices = matchingShops
                    if !choices.isEmpty {
                        JournalSuggestionsBar(matches: choices, hint: "Fill shop or brand") { name in
                            input.shop = name
                            focus = .variety
                        }
                    }
                }
                Spacer()
                Button("Done") { focus = nil }.accessibilityIdentifier("finishTyping")
            }
        }
        .foregroundStyle(Color.daybookInk)
        .onChange(of: ledger.version, initial: true) { _, _ in
            if let purchase, let snapshot = ledger.snapshot {
                let receipts = LedgerPriceSeries.purchases(for: purchase, in: snapshot)
                previous = LedgerPriceSeries.previousPurchase(before: purchase, in: receipts)
                hasOtherPurchases = receipts.count > 1
            }
            suggestions = ledger.snapshot.map(JournalSuggestions.init)
            var seen = Set<String>()
            shops = ledger.snapshot?.purchases.compactMap(\.shop).filter { seen.insert(ItemName.key($0)).inserted } ?? []
        }
        .disabled(ledger.isBusy || saving)
        .interactiveDismissDisabled(saving || ledger.isBusy)
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .presentationDetents([.large])
        .task { if purchase == nil { focus = input.item.isEmpty ? .item : .amount } }
        .alert("Couldn’t finish", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(failure ?? "") }
        .sheet(item: $route, onDismiss: {
            if let purchase, ledger.snapshot?.purchases.contains(purchase) != true { dismiss() }
            if savingCurrency { dismiss() }
        }) { destination in
            Group {
                switch destination {
                case .currency: CurrencySheet(ledger: ledger)
                case .history:
                    if let purchase { PriceHistory(ledger: ledger, purchase: purchase) }
                case .changes:
                    if let purchase { EntryHistory(ledger: ledger, purchase: purchase) }
                case .trends:
                    if let purchase, let snapshot = ledger.snapshot {
                        let month = SpendingTrends.monthIndex(for: purchase.paidDay, today: PurchaseDay.key(.now))
                        TrendsView(snapshot: snapshot, currency: purchase.currency,
                                   initialScope: .item(purchase.category, purchase.item, purchase.variety),
                                   initialMonth: month ?? 5)
                    }
                }
            }
            .modifier(PrivacyCover())
        }
        .modifier(PrivacyCover())
    }

    @State private var savingCurrency = false

    private var date: some View {
        let day = PurchaseDay.date(input.day) ?? .now
        let today = PurchaseDay.key(.now)
        let style = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        let stamp = day.formatted(input.day.prefix(4) == today.prefix(4) ? style : style.year())
        let prefix = input.day == today ? "Today · " : ""
        return VStack(spacing: 0) {
            Button {
                focus = nil
                datePicker.toggle()
            } label: {
                HStack {
                    Label("Date", systemImage: "calendar")
                    Spacer()
                    Text(prefix + stamp)
                    Image(systemName: "chevron.down").font(.caption2)
                }.frame(minHeight: 46)
            }
            .accessibilityHint("Change the purchase date")
            if purchase != nil || !pending {
                Divider()
                HStack {
                    Label("Category", systemImage: "tag")
                    Spacer()
                    categoryMenu
                }
            }
            if datePicker {
                DatePicker("Purchase date", selection: Binding(
                    get: { day },
                    set: { input.day = PurchaseDay.key($0); datePicker = false }
                ), in: ...PurchaseDay.pickerLimit(original: purchase?.paidDay ?? input.day), displayedComponents: .date)
                .datePickerStyle(.graphical)
            }
        }
    }

    private var categoryMenu: some View {
        let automatic = ExpenseCategory.suggested(for: input.item)
        let current = input.categoryOverride ?? automatic
        return Menu {
            Picker("Category", selection: $input.categoryOverride) {
                Text("Automatic · \(automatic.title)").tag(ExpenseCategory?.none)
                ForEach(ExpenseCategory.allCases) { category in
                    Text(category.title).tag(Optional(category))
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(current.title)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 44)
        }
        .accessibilityLabel("Category")
        .accessibilityValue(current.title)
        .accessibilityIdentifier("expenseCategory")
    }

    @ViewBuilder private var inputs: some View {
        field("Item", placeholder: "Item name", text: $input.item, id: "itemInput", key: .item)
        field(currency.map { "Amount (\($0.code))" } ?? "Amount", placeholder: purchase == nil ? "Add later" : "Price",
              text: $input.amount, id: purchase == nil ? "amountInput" : "editAmountInput", key: .amount)
        date.font(.subheadline).padding(.horizontal, 14).ledgerPanel()
        // Keep the disclosure button separate so the fields retain their
        // own accessibility labels, focus and identifiers when expanded.
        Button {
            focus = nil
            labelsExpanded.toggle()
        } label: {
            let details = [input.quantity, input.variety, input.shop].filter { !$0.isEmpty }
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("More details", systemImage: "slider.horizontal.3").font(.subheadline)
                    Text(details.isEmpty ? "Quantity, shop/brand & variety" : details.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Color.journalMuted)
                }
                Spacer()
                Image(systemName: labelsExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .ledgerPanel().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(labelsExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("moreDetails")
        if labelsExpanded {
            field(quantityTitle(for: input.item), placeholder: quantityPrompt(for: input.item),
                  text: $input.quantity, id: "quantityInput", key: .quantity)
            PurchaseLabelFields(shop: $input.shop, variety: $input.variety, focus: $focus)
        }
        if input.quantity.isEmpty, !input.item.isEmpty,
           let prior = QuantityReminder.lastQuantity(for: input.item, variety: PurchaseDraft.trimmedLabel(input.variety),
                                                     in: ledger.snapshot) {
            Button("Use last quantity · \(localizedQuantity(prior))") {
                input.quantity = localizedQuantity(prior)
                labelsExpanded = true
                focus = nil
            }
            .font(.subheadline).accessibilityIdentifier("useLastQuantity")
        }
        if let currency, let draft = try? input.draft(), let unit = draft.unitPrice(in: currency) {
            Text(unit.label).font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("entryRate")
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, id: String,
                       key: EntryField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LedgerFieldLabel(title: label, optional: key == .quantity)
            TextField(placeholder, text: text, prompt: Text(placeholder).foregroundColor(.journalMuted))
                .focused($focus, equals: key)
                .keyboardType(key == .amount ? .decimalPad : .default)
                .autocorrectionDisabled(key == .quantity)
                .textInputAutocapitalization(key == .item ? .sentences : .never)
                .submitLabel(key == .item ? .next : .done)
                .onSubmit { focus = key == .item ? .amount : nil }
                .accessibilityLabel(label)
                .accessibilityIdentifier(id)
                .ledgerInput(focused: focus == key)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded {
                    if focus != key { focus = key }
                })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func original(_ old: Purchase, updatedAmount: Int64) -> some View {
        let delta = updatedAmount - old.amountMinor
        return VStack(alignment: .leading, spacing: 6) {
            Text("Previously paid · \(old.price)").ledgerSectionLabel()
            Text("Spending \(delta > 0 ? "increases" : "decreases") by \(old.currency.code) \(old.currency.formatted(abs(delta))).")
                .font(.subheadline).foregroundStyle(Color.journalBody)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .ledgerPanel()
    }

    @ViewBuilder private func details(_ old: Purchase) -> some View {
        Button {
            focus = nil
            route = .changes
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.journalBody)
                Text("Entry history").font(.journal(.body))
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.journalMuted)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Color.journalRule.frame(height: 0.5) }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("entryHistory")
        Button(role: .destructive) { delete(old) } label: {
            HStack(spacing: 8) {
                Image("Etching-delete").resizable().scaledToFit().frame(width: 21, height: 21)
                Text("Delete expense").font(.subheadline.weight(.medium))
            }.foregroundStyle(Color.accentColor).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("deleteExpense")
    }

    private func delete(_ item: Purchase) {
        guard !saving, !ledger.isBusy else { return }
        focus = nil
        saving = true
        let generation = ledger.generation
        Task {
            defer { saving = false }
            guard generation == ledger.generation else { return }
            do {
                try await ledger.replaceJournal(.erasePurchase(item))
                dismiss()
            }
            catch { failure = error.localizedDescription }
        }
    }

    private func commit() {
        guard !saving, !ledger.isBusy, let current = ledger.snapshot else { return }
        focus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                let draft = try input.draft()
                if let purchase {
                    try await ledger.apply(.edit(draft, purchase))
                } else if pending {
                    let text = [draft.quantity, draft.item, "?"].compactMap { $0 }.joined(separator: " ")
                    let message = ChatInput(id: draft.id, text: text, day: draft.paidDay, format: draft.format,
                                            currency: current.currency, chatID: current.activeChatID)
                    try await ledger.apply(.addUnpriced(message, item: draft.item, quantity: draft.quantity,
                                                        shop: draft.shop, variety: draft.variety))
                } else {
                    try draft.validate()
                    if let currency { _ = try draft.minorUnits(in: currency) }
                    try await ledger.apply(.add(draft))
                    if ledger.snapshot?.currency == nil {
                        didSubmit?()
                        savingCurrency = true
                        route = .currency
                        return
                    }
                }
                didSubmit?()
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}
