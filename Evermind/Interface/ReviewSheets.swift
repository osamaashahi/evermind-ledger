import SwiftUI

struct CurrencySheet: View {
    let ledger: LedgerSession
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var prices: [UUID: String] = [:]
    @State private var failure: String?
    private let suggested = LedgerCurrency.suggested
    private let currencies = LedgerCurrency.availableCodes.compactMap { LedgerCurrency.lookup($0) }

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
                if search.isEmpty {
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
            .navigationTitle("Which currency?")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } }
            }
            .alert("Check your price", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(failure ?? "") }
            .disabled(ledger.isBusy)
        }
        .interactiveDismissDisabled(ledger.isBusy)
    }

    private func row(_ currency: LedgerCurrency, suggested: Bool) -> some View {
        Button {
            Task {
                do {
                    try await ledger.apply(.confirm(currency, prices: prices))
                    UIAccessibility.post(notification: .announcement, argument: "Currency selected. Expenses saved.")
                    dismiss()
                } catch {
                    search = ""
                    failure = error.localizedDescription + " You can edit the amount above the currency list."
                }
            }
        } label: {
            HStack(spacing: 12) {
                Text(currency.code)
                    .font(.subheadline.bold())
                    .frame(minWidth: 52, minHeight: 34)
                    .background(Color.lagoon.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                Text(currency.name).foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: "arrow.right").font(.footnote.bold())
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Use \(currency.name), \(currency.code)")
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
    let currency: LedgerCurrency?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Your ledger") {
                    LabeledContent("Currency", value: currency?.code ?? "Choose after first entry")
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
    }
}
