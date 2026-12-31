import SwiftUI

enum EntryField: Hashable { case item, amount, quantity }

struct EntryFields {
    private(set) var operationID = UUID()
    private(set) var format = AmountFormat()
    var item = "" { didSet { if item != oldValue { operationID = UUID() } } }
    var amount = "" {
        didSet {
            if amount != oldValue { operationID = UUID() }
            if oldValue.isEmpty { format = AmountFormat() }
        }
    }
    var quantity = "" { didSet { if quantity != oldValue { operationID = UUID() } } }
    var day = PurchaseDay.key(Date()) { didSet { if day != oldValue { operationID = UUID() } } }

    init(purchase: Purchase?, day: String?) {
        item = purchase?.item ?? ""
        if let purchase { amount = purchase.currency.formatted(purchase.amountMinor) }
        quantity = localizedQuantity(purchase?.quantity)
        self.day = purchase?.paidDay ?? day ?? PurchaseDay.key(Date())
    }

    func draft() throws -> PurchaseDraft {
        let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = try canonicalQuantity(quantity)
        try PurchaseDraft.validateItem(name, quantity: value)
        return PurchaseDraft(id: operationID, item: name, amount: amount.trimmingCharacters(in: .whitespaces),
                             format: format, paidDay: day, quantity: value)
    }
}

func localizedQuantity(_ value: String?) -> String {
    (value ?? "").replacingOccurrences(of: ".", with: AmountFormat().decimalSeparator)
}

func canonicalQuantity(_ text: String) throws -> String? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.isEmpty { return nil }
    guard let result = LedgerQuantity.parse(value, decimalSeparator: AmountFormat().decimalSeparator) else {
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
    return date.formatted(.dateTime.locale(Locale(identifier: "en")).day().month(.abbreviated).year())
}

struct LedgerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.actionBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

struct DaybookExpenseSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase?
    @State private var input: EntryFields
    @State private var saving = false
    @State private var failure: String?
    @State private var datePicker = false
    @State private var route: Route?
    @State private var undo = false
    @FocusState private var focus: EntryField?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    private enum Route: String, Identifiable {
        case history, source, compare, currency
        var id: String { rawValue }
    }

    init(ledger: LedgerSession, purchase: Purchase? = nil, day: String? = nil) {
        self.ledger = ledger
        self.purchase = purchase
        _input = State(initialValue: EntryFields(purchase: purchase, day: day))
    }

    private var currency: LedgerCurrency? { purchase?.currency ?? ledger.snapshot?.currency }
    private var pending: Bool { input.amount.trimmingCharacters(in: .whitespaces).isEmpty }
    private var unchanged: Bool {
        guard let purchase, let draft = try? input.draft() else { return false }
        return draft.item == purchase.item && draft.quantity == purchase.quantity &&
            draft.paidDay == purchase.paidDay && (try? draft.minorUnits(in: purchase.currency)) == purchase.amountMinor
    }

    private var title: String {
        if purchase != nil { return "Save changes" }
        if input.item.isEmpty { return "Save expense" }
        if pending { return "Save as pending" }
        return currency == nil ? "Continue to currency" : "Save expense"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DaybookSheetTitle(title: purchase == nil ? "New expense" : "Expense details")
                date
                inputs
                if let purchase {
                    original(purchase)
                }
                Button(title, action: commit)
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityIdentifier(purchase == nil ? "addExpense" : "applyEdit")
                    .disabled(input.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (purchase != nil && pending) || unchanged)
                if let purchase { details(purchase) }
            }
            .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 25)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }.accessibilityIdentifier("finishTyping")
            }
        }
        .foregroundStyle(Color.daybookInk)
        .disabled(ledger.isBusy || saving)
        .interactiveDismissDisabled(saving)
        .presentationCornerRadius(30)
        .presentationBackground(Color.conversation)
        .presentationDetents(purchase == nil && !size.isAccessibilitySize ? [.height(424), .large] : [.large])
        .task { if purchase == nil { focus = .item } }
        .alert("Couldn’t save", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(failure ?? "") }
        .confirmationDialog("Undo this expense?", isPresented: $undo, titleVisibility: .visible) {
            Button("Undo expense", role: .destructive) { commit(removing: true) }
        } message: { Text("This removes the expense from spending and keeps its history.") }
        .sheet(item: $route, onDismiss: {
            if let purchase, ledger.snapshot?.purchases.contains(purchase) != true { dismiss() }
            if savingCurrency { dismiss() }
        }) { destination in
            Group {
                switch destination {
                case .currency: CurrencySheet(ledger: ledger)
                case .source:
                    if let purchase { SourceSheet(ledger: ledger, purchase: purchase) }
                case .compare:
                    if let purchase { ComparePrice(ledger: ledger, purchase: purchase) }
                case .history:
                    if let purchase { PriceHistory(ledger: ledger, purchase: purchase) }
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
        let style = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day().locale(Locale(identifier: "en_US"))
        let stamp = day.formatted(input.day.prefix(4) == today.prefix(4) ? style : style.year())
        let prefix = input.day == today ? "Today · " : ""
        let hint = purchase == nil ? ". Leave a price blank to finish later." : ""
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                focus = nil
                datePicker.toggle()
            } label: {
                Text(prefix + stamp + hint)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 38)
            }
            .accessibilityHint("Change the purchase date")
            if datePicker {
                DatePicker("Purchase date", selection: Binding(
                    get: { min(day, .now) },
                    set: { input.day = PurchaseDay.key($0); datePicker = false }
                ), in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
            }
        }
    }

    @ViewBuilder private var inputs: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
        layout {
            field("Item", placeholder: "Item name", text: $input.item, id: "itemInput", key: .item)
            field(currency.map { "Amount (\($0.code))" } ?? "Amount", placeholder: purchase == nil ? "Pending" : "Price",
                  text: $input.amount, id: purchase == nil ? "amountInput" : "editAmountInput", key: .amount)
        }
        field("Quantity", placeholder: "e.g. 2 L or 500 g", text: $input.quantity, id: "quantityInput", key: .quantity)
        if let currency, let draft = try? input.draft(), let unit = draft.unitPrice(in: currency) {
            Text(unit.label).font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("entryRate")
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, id: String,
                       key: EntryField) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(label).font(.caption.weight(.semibold))
                if key == .quantity { Text("Optional").font(.caption2) }
            }.foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .focused($focus, equals: key)
                .keyboardType(key == .amount ? .decimalPad : .default)
                .submitLabel(key == .item ? .next : .done)
                .onSubmit { focus = key == .item ? .amount : nil }
                .accessibilityLabel(label)
                .accessibilityIdentifier(id)
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(Color.paper, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(focus == key ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: focus == key ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func original(_ old: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Original").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text([old.item, old.quantity, old.price].compactMap { $0 }.joined(separator: " · "))
            if let draft = try? input.draft(), let minor = try? draft.minorUnits(in: old.currency), minor != old.amountMinor {
                let delta = minor - old.amountMinor
                Text("Spending \(delta > 0 ? "increases" : "decreases") by \(old.currency.code) \(old.currency.formatted(abs(delta))).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func details(_ old: Purchase) -> some View {
        if old.unitPrice != nil {
            HStack(spacing: 20) {
                Button("Compare a price") { focus = nil; route = .compare }.accessibilityIdentifier("entryCompare")
                Button("Price history") { focus = nil; route = .history }.accessibilityIdentifier("entryHistory")
            }
            .disabled(!unchanged)
        }
        Button("View original entry and edits") { focus = nil; route = .source }
            .accessibilityIdentifier("entrySource")
        Divider()
        Button("Undo expense", role: .destructive) { focus = nil; undo = true }
            .accessibilityIdentifier("undoExpense")
    }

    private func commit() { commit(removing: false) }

    private func commit(removing: Bool) {
        guard !saving, !ledger.isBusy, let current = ledger.snapshot else { return }
        focus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                if removing, let purchase {
                    try await ledger.apply(.undo(purchase, UUID()))
                } else {
                    let draft = try input.draft()
                    if let purchase {
                        try await ledger.apply(.edit(draft, purchase))
                    } else if pending {
                        let text = [draft.quantity, draft.item, "?"].compactMap { $0 }.joined(separator: " ")
                        let message = ChatInput(id: draft.id, text: text, day: draft.paidDay, format: draft.format,
                                                currency: current.currency, chatID: current.activeChatID)
                        try await ledger.apply(.addUnpriced(message, item: draft.item, quantity: draft.quantity))
                    } else {
                        try draft.validate()
                        if let currency = current.currency { _ = try draft.minorUnits(in: currency) }
                        try await ledger.apply(.add(draft))
                        if ledger.snapshot?.currency == nil {
                            savingCurrency = true
                            route = .currency
                            return
                        }
                    }
                }
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}
