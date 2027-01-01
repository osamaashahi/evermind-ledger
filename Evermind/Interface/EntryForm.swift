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

    func deleteExpenseConfirmation(ledger: LedgerSession, purchase: Binding<Purchase?>) -> some View {
        modifier(DeleteExpenseConfirmation(ledger: ledger, purchase: purchase))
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

private struct DeleteExpenseConfirmation: ViewModifier {
    let ledger: LedgerSession
    @Binding var purchase: Purchase?
    @State private var deleting = false
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .disabled(deleting)
            .alert("Delete expense?", isPresented: Binding(
                get: { purchase != nil }, set: { if !$0 { purchase = nil } }
            ), presenting: purchase) { item in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { delete(item) }
                    .accessibilityIdentifier("confirmDeleteExpense")
                    .disabled(ledger.isBusy || deleting)
            } message: { item in
                Text(verbatim: "\(item.item) · \(item.price)\nThe original text and history will also be deleted. This can’t be undone.")
            }
            .alert("Couldn’t delete expense", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(failure ?? "") }
    }

    private func delete(_ item: Purchase) {
        guard !deleting else { return }
        deleting = true
        let session = ledger.generation
        Task {
            defer { deleting = false }
            guard session == ledger.generation else { return }
            do { try await ledger.replaceJournal(.erasePurchase(item)) }
            catch { failure = error.localizedDescription }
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

struct DaybookExpenseSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase?
    @State private var input: EntryFields
    @State private var saving = false
    @State private var failure: String?
    @State private var datePicker = false
    @State private var route: Route?
    @State private var deleting: Purchase?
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
            VStack(alignment: .leading, spacing: 14) {
                DaybookSheetTitle(title: purchase == nil ? "New expense" : "Expense details")
                date
                inputs
                if let purchase, !unchanged {
                    original(purchase)
                }
                Button(title, action: commit)
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityIdentifier(purchase == nil ? "addExpense" : "applyEdit")
                    .disabled(input.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (purchase != nil && pending) || unchanged)
                if let purchase { details(purchase) }
            }
            .padding(.horizontal, 21).padding(.top, 13).padding(.bottom, 25)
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
        .interactiveDismissDisabled(saving || ledger.isBusy)
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .presentationDetents(purchase == nil && !size.isAccessibilitySize ? [.height(424), .large] : [.large])
        .task { if purchase == nil { focus = .item } }
        .alert("Couldn’t save", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(failure ?? "") }
        .deleteExpenseConfirmation(ledger: ledger, purchase: $deleting)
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
                    .font(.subheadline).foregroundStyle(Color.journalBody)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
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
        VStack(alignment: .leading, spacing: 6) {
            LedgerFieldLabel(title: label, optional: key == .quantity)
            TextField(placeholder, text: text, prompt: Text(placeholder).foregroundColor(.journalMuted))
                .focused($focus, equals: key)
                .keyboardType(key == .amount ? .decimalPad : .default)
                .submitLabel(key == .item ? .next : .done)
                .onSubmit { focus = key == .item ? .amount : nil }
                .accessibilityLabel(label)
                .accessibilityIdentifier(id)
                .ledgerInput(focused: focus == key)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func original(_ old: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Original").ledgerSectionLabel()
            Text([old.item, old.quantity, old.price].compactMap { $0 }.joined(separator: " · "))
                .font(.journal(.title3)).monospacedDigit()
            if let draft = try? input.draft(), let minor = try? draft.minorUnits(in: old.currency), minor != old.amountMinor {
                let delta = minor - old.amountMinor
                Text("Spending \(delta > 0 ? "increases" : "decreases") by \(old.currency.code) \(old.currency.formatted(abs(delta))).")
                    .font(.subheadline).foregroundStyle(Color.journalBody)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .ledgerPanel()
    }

    @ViewBuilder private func details(_ old: Purchase) -> some View {
        if old.unitPrice != nil {
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 20))
            layout {
                Button("Compare a price") { focus = nil; route = .compare }
                    .frame(minHeight: 44).accessibilityIdentifier("entryCompare")
                Button("Price history") { focus = nil; route = .history }
                    .frame(minHeight: 44).accessibilityIdentifier("entryHistory")
            }
            .font(.subheadline.weight(.medium))
            .disabled(!unchanged)
        }
        Divider().overlay(Color.journalRule)
        let actions = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 16))
        actions {
            Button("Entry history") { focus = nil; route = .source }
                .frame(minHeight: 44).accessibilityIdentifier("entrySource")
            if !size.isAccessibilitySize { Spacer() }
            Button("Delete expense", role: .destructive) { focus = nil; deleting = old }
                .frame(minHeight: 44).accessibilityIdentifier("deleteExpense")
        }
        .font(.subheadline.weight(.medium))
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
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}
