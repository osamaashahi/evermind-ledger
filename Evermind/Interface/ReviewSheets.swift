import SwiftUI

struct CurrencySheet: View {
    enum Mode { case firstChoice, changeDefault }

    let ledger: LedgerSession
    let mode: Mode
    @State private var proposed: LedgerCurrency?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var prices: [UUID: String] = [:]
    @State private var failure: String?
    private var hint: LedgerCurrency? {
        guard let snapshot = ledger.snapshot else { return nil }
        return snapshot.messages.currencyHint(for: snapshot.pending)
    }
    private var suggested: LedgerCurrency? { hint ?? LedgerCurrency.suggested }
    private let currencies = LedgerCurrency.availableCodes.compactMap { LedgerCurrency.lookup($0) }

    init(ledger: LedgerSession, mode: Mode = .firstChoice) {
        self.ledger = ledger
        self.mode = mode
    }

    private var matches: [LedgerCurrency] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return currencies.filter {
            term.isEmpty || $0.code.localizedCaseInsensitiveContains(term)
                || $0.name.localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if mode == .changeDefault, let current = ledger.snapshot?.currency {
                    Section {
                        LabeledContent("Current default", value: current.code)
                    } footer: {
                        Text("Choose a currency for new expenses. Existing prices and currencies stay the same.")
                    }
                } else if mode == .firstChoice && search.isEmpty {
                    Section {
                        ForEach(ledger.snapshot?.pending ?? []) { draft in
                            LabeledContent(draft.item) {
                                TextField("Amount", text: Binding(
                                    get: { prices[draft.id] ?? draft.amount },
                                    set: { prices[draft.id] = $0 }
                                ))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("Amount for \(draft.item)")
                            }
                        }
                    } header: {
                        Text("Waiting to save")
                    } footer: {
                        Text("Tap a price to correct it. Choose the currency to save these expenses and use it for future entries.")
                    }
                    if let suggested {
                        Section("Suggested") { row(suggested, suggested: true) }
                    }
                }
                Section("Choose a currency") {
                    ForEach(matches, id: \.code) { currency in
                        row(currency, suggested: false)
                    }
                    if matches.isEmpty { Text("No matching currencies").foregroundStyle(.secondary) }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name or currency code")
            .navigationTitle(mode == .changeDefault ? "Change currency" : "Which currency?")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(mode == .changeDefault ? "Cancel" : "Later") { dismiss() }
                        .accessibilityIdentifier("dismissCurrency")
                }
            }
            .alert(mode == .changeDefault ? "Change default currency?" : "Use a different currency?", isPresented: Binding(
                get: { proposed != nil }, set: { if !$0 { proposed = nil } }
            ), presenting: proposed) { currency in
                Button("Use \(currency.code)") { apply(currency, overriding: hint) }
                    .accessibilityIdentifier("confirmCurrencyChange")
                Button("Cancel", role: .cancel) {}
                    .accessibilityIdentifier("cancelCurrencyChange")
            } message: { currency in
                if mode == .firstChoice, let hint {
                    Text("Your message says \(hint.code). Save the waiting amounts in \(currency.code) instead, without converting them?")
                } else {
                    Text("New expenses will use \(currency.name) (\(currency.code)). Existing prices and currencies stay the same.")
                }
            }
            .alert(mode == .changeDefault ? "Couldn’t change currency" : "Check your price", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(failure ?? "") }
            .disabled(ledger.isBusy)
        }
        .interactiveDismissDisabled(ledger.isBusy)
    }

    private func apply(_ currency: LedgerCurrency, overriding original: LedgerCurrency? = nil) {
        Task {
            do {
                switch mode {
                case .firstChoice:
                    try await ledger.apply(.confirm(currency, prices: prices, overriding: original))
                    UIAccessibility.post(notification: .announcement, argument: "Currency selected. Expenses saved.")
                case .changeDefault:
                    try await ledger.apply(.setDefault(currency))
                    UIAccessibility.post(notification: .announcement, argument: "Default currency changed to \(currency.code).")
                }
                dismiss()
            } catch {
                search = ""
                let hint = mode == .firstChoice ? " You can edit the amount above the currency list." : ""
                failure = error.localizedDescription + hint
            }
        }
    }

    private func row(_ currency: LedgerCurrency, suggested: Bool) -> some View {
        let isCurrent = mode == .changeDefault && ledger.snapshot?.currency == currency
        return Button {
            if mode == .changeDefault || (hint != nil && hint != currency) {
                proposed = currency
            } else {
                apply(currency)
            }
        } label: {
            HStack(spacing: 12) {
                Text(currency.code)
                    .font(.subheadline.bold())
                    .frame(minWidth: 52, minHeight: 34)
                    .background(Color.lagoon.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                Text(currency.name).foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: isCurrent ? "checkmark" : "arrow.right").font(.footnote.bold())
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(isCurrent || (mode == .changeDefault && ledger.snapshot?.pending.isEmpty != true))
        .accessibilityLabel(isCurrent ? "Current default, \(currency.name), \(currency.code)" : "Use \(currency.name), \(currency.code)")
        .accessibilityIdentifier(suggested ? "currencySuggestion" : "currency-\(currency.code)")
    }
}

struct EditSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase
    @State private var input: EntryFields
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: EntryField?

    init(ledger: LedgerSession, purchase: Purchase) {
        self.ledger = ledger
        self.purchase = purchase
        _input = State(initialValue: EntryFields(purchase))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    EntryForm(title: "Expense details", fields: $input, currency: purchase.currency,
                              focus: $focus, today: PurchaseDay.key(Date()), editing: true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Original").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(purchase.item) · \(purchase.price)")
                        Text(dayLabel(purchase.paidDay, today: PurchaseDay.key(Date())))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let next = try? input.draft.minorUnits(in: purchase.currency) {
                            let delta = next - purchase.amountMinor
                            if delta != 0 {
                                let change = purchase.currency.formatted(abs(delta))
                                Text("Spending \(delta > 0 ? "increases" : "decreases") by \(purchase.currency.code) \(change).")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                    }
                    if let failure { Text(failure).foregroundStyle(.red) }
                    Button("Save changes") {
                        focus = nil
                        let draft = input.draft
                        Task {
                            do {
                                try await ledger.apply(.edit(draft, purchase))
                                dismiss()
                            } catch {
                                failure = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityIdentifier("applyEdit")
                }
                .padding(22)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }.accessibilityIdentifier("finishTyping")
                }
            }
            .disabled(ledger.isBusy)
        }
        .interactiveDismissDisabled(ledger.isBusy)
    }
}

struct AboutSheet: View {
    let ledger: LedgerSession
    @State private var changingCurrency = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Your ledger") {
                    if let snapshot = ledger.snapshot, let currency = snapshot.currency {
                        LabeledContent("Default currency", value: currency.code)
                            .accessibilityIdentifier("defaultCurrency")
                        Button("Change currency") { changingCurrency = true }
                            .disabled(ledger.isBusy || !snapshot.pending.isEmpty)
                            .accessibilityHint("Choose the currency for future expenses.")
                            .accessibilityIdentifier("changeCurrency")
                        if !snapshot.pending.isEmpty {
                            Text("Save or discard pending expenses before changing the currency.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        LabeledContent("Currency", value: "Choose after first entry")
                    }
                    LabeledContent("Storage", value: "This iPhone")
                }
                Section("Test build") {
                    Text("Use sample expenses while we verify recovery. This ledger is excluded from device backups.")
                    Text("Undo removes an expense from spending and keeps its history.")
                }
            }
            .navigationTitle("About Evermind")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $changingCurrency) {
            CurrencySheet(ledger: ledger, mode: .changeDefault)
                .tint(.accentColor)
                .modifier(PrivacyCover())
        }
    }
}
