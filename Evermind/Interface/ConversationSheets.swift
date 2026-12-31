import SwiftUI

struct PriceSheet: View {
    let ledger: LedgerSession
    let message: ChatMessage
    let part: ChatPart
    let number: ChatMessage?
    @State private var amount = ""
    @State private var format = AmountFormat()
    @State private var operation = UUID()
    @FocusState private var typing: Bool

    init(ledger: LedgerSession, message: ChatMessage, part: ChatPart, number: ChatMessage? = nil) {
        self.ledger = ledger
        self.message = message
        self.part = part
        self.number = number
    }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Enter price", action: message.currency == nil
                         ? "Continue to currency" : "Save price", identifier: "savePrice",
                         finishTyping: { typing = false }, prepare: reply) {
            Section("Original message") {
                Text(verbatim: message.input.text)
                LabeledContent("Purchase date", value: dayLabel(message.input.day, today: ""))
                if let quantity = part.quantity {
                    LabeledContent("Quantity", value: localizedQuantity(quantity))
                }
            }
            Section {
                if let number {
                    LabeledContent("Your reply", value: number.input.text)
                        .monospacedDigit().accessibilityIdentifier("priceInput")
                } else {
                    TextField("Amount", text: $amount)
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .accessibilityLabel("Price for \(part.item)")
                        .accessibilityIdentifier("priceInput")
                        .onChange(of: amount) { _, _ in operation = UUID() }
                }
                if let currency = message.currency {
                    LabeledContent("Currency", value: currency.code)
                    if let minor = try? replyFormat.minorUnits(replyAmount, currency: currency) {
                        LabeledContent("To record", value: "\(currency.code) \(currency.formatted(minor))")
                            .monospacedDigit()
                    }
                }
            } header: {
                Text("How much was \(part.item)?").textCase(nil).font(.headline)
            } footer: {
                if message.currency == nil {
                    Text("Choose your currency next. Nothing counts until you confirm it.")
                } else if let currency = message.currency, currency != ledger.snapshot?.currency {
                    Text("This purchase keeps its original currency.")
                }
            }
        }
    }

    // An explicitly selected number must stay attached to its original text
    // and captured number format, even if the device settings have changed.
    private var replyAmount: String { number?.input.text ?? amount }
    private var replyFormat: AmountFormat { number?.input.format ?? format }

    private func reply() throws -> LedgerSession.Change {
        guard part.messageID == message.id, part.needsPrice else { throw LedgerError.conflict }
        if let currency = message.currency {
            _ = try replyFormat.minorUnits(replyAmount, currency: currency)
        } else {
            try replyFormat.validate(replyAmount)
        }
        return .price(PriceReply(id: operation, part: part, amount: replyAmount,
                                 format: replyFormat, numberMessage: number?.id))
    }
}

struct MessageReviewSheet: View {
    let ledger: LedgerSession
    let message: ChatMessage
    @State private var entries: [ReviewEntry]
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case item(UUID), price(UUID), quantity(UUID)
    }

    init(ledger: LedgerSession, message: ChatMessage) {
        self.ledger = ledger
        self.message = message
        let entries = message.proposal?.entries.map { suggestion in
            ReviewEntry(source: suggestion, day: message.input.day, item: suggestion.item, amount: suggestion.amount ?? "",
                        quantity: localizedQuantity(suggestion.quantity), format: suggestion.amount == nil ? AmountFormat() : message.input.format)
        }
        _entries = State(initialValue: entries ?? [ReviewEntry(day: message.input.day)])
    }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Review expenses", action: buttonTitle,
                         identifier: "saveReview", finishTyping: { focus = nil }, prepare: review) {
            Section {
                Text(verbatim: message.input.text)
            } header: {
                Text("Original message")
            } footer: {
                Text("Include each purchase once. Enter the total paid for each item.")
            }
            ForEach($entries) { $entry in
                Section {
                    TextField("Item", text: $entry.item)
                        .accessibilityIdentifier("reviewItem")
                        .focused($focus, equals: .item(entry.id))
                        .submitLabel(.next)
                        .onSubmit { focus = .price(entry.id) }
                    HStack {
                        TextField("Amount", text: $entry.amount)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("reviewAmount")
                            .focused($focus, equals: .price(entry.id))
                        if let currency = message.currency {
                            Text(currency.code).font(.subheadline.bold()).foregroundStyle(.secondary)
                        }
                    }
                    TextField("Quantity (optional), e.g. 2 L", text: $entry.quantity)
                        .accessibilityLabel("Quantity")
                        .accessibilityIdentifier("reviewQuantity")
                        .focused($focus, equals: .quantity(entry.id))
                    if let currency = message.currency, let label = entry.rate(in: currency) {
                        Text(verbatim: label).font(.footnote).foregroundStyle(Color.accentColor)
                    }
                    if entry.canWait(on: message.input.day) {
                        Text("Leave this price blank to add it later.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if entry.format != AmountFormat(), let currency = message.currency,
                       let minor = try? entry.format.minorUnits(entry.amount, currency: currency) {
                        LabeledContent("To record", value: "\(currency.code) \(currency.formatted(minor))")
                            .monospacedDigit()
                    }
                    DatePicker("Purchase date", selection: Binding(
                        get: { PurchaseDay.date(entry.day) ?? .now },
                        set: { $entry.day.wrappedValue = PurchaseDay.key($0) }
                    ), in: ...max(Date.now, PurchaseDay.date(message.input.day) ?? .now), displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "en"))
                    if entries.count > 1 {
                        Button("Remove item", role: .destructive) {
                            focus = nil
                            let id = entry.id
                            entries.removeAll { $0.id == id }
                        }
                        .accessibilityLabel("Remove \(entry.item.isEmpty ? "item" : entry.item)")
                    }
                }
            }
            if entries.count > 1,
               let total = try? AmountFormat.total(priced.map { ($0.amount, $0.format) }, currency: message.currency) {
                LabeledContent(priced.count == entries.count ? "Total" : "Subtotal", value: total)
                    .font(.headline).monospacedDigit()
                    .accessibilityIdentifier("reviewTotal")
            }
            Button {
                let entry = ReviewEntry(day: message.input.day)
                entries.append(entry)
                focus = .item(entry.id)
            } label: {
                Label("Add another item", systemImage: "plus.circle")
            }
            .accessibilityIdentifier("addReviewItem")
        }
        .onAppear {
            if let missing = entries.first(where: { !$0.item.isEmpty && $0.amount.isEmpty }) {
                focus = .price(missing.id)
            }
        }
    }

    private var priced: [ReviewEntry] {
        entries.filter { !$0.canWait(on: message.input.day) }
    }

    private var buttonTitle: String {
        if priced.isEmpty { return "Add price later" }
        if message.currency == nil { return "Continue to currency" }
        return priced.count == 1 ? "Save expense" : "Save \(priced.count) expenses"
    }

    private func review() throws -> LedgerSession.Change {
        if let proposal = message.proposal, proposal.entries.count == entries.count,
           zip(proposal.entries, entries).allSatisfy({ source, entry in
               source.item == entry.item && (source.amount ?? "") == entry.amount &&
                   localizedQuantity(source.quantity) == entry.quantity &&
                   (source.amount == nil || entry.format == proposal.format) && entry.day == proposal.day
           }) {
            return .confirmProposal(proposal)
        }
        let items = try entries.map { entry -> ReviewedExpense in
            if let source = entry.source, entry.canWait(on: message.input.day) {
                return .unpriced(source)
            }
            let draft = PurchaseDraft(id: entry.id, item: entry.item.trimmingCharacters(in: .whitespacesAndNewlines),
                                      amount: entry.amount, format: entry.format, paidDay: entry.day,
                                      quantity: try canonicalQuantity(entry.quantity))
            if let currency = message.currency {
                _ = try draft.minorUnits(in: currency)
            } else {
                try draft.validate()
            }
            return .priced(draft)
        }
        return .review(message.id, items)
    }
}

private struct ReviewEntry: Identifiable {
    let id = UUID()
    var source: ChatEntry? = nil

    func canWait(on originalDay: String) -> Bool {
        guard let source else { return false }
        return source.amount == nil && amount.isEmpty && item == source.item && day == originalDay
            && quantity == localizedQuantity(source.quantity)
    }

    func rate(in currency: LedgerCurrency) -> String? {
        guard let parsed = LedgerQuantity.parse(quantity, decimalSeparator: AmountFormat().decimalSeparator),
              let minor = try? format.minorUnits(amount, currency: currency) else { return nil }
        return parsed.unitPrice(amountMinor: minor, currency: currency)?.label
    }

    var day: String
    var item = ""
    var amount = "" {
        didSet {
            // Clearing a prefilled amount starts a new input in the current format.
            if amount.isEmpty { format = AmountFormat() }
        }
    }
    var quantity = ""
    var format = AmountFormat()
}

private struct ConversationForm<Fields: View>: View {
    let ledger: LedgerSession
    let title: String
    let action: String
    let identifier: String
    let finishTyping: () -> Void
    let prepare: () throws -> LedgerSession.Change
    let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?

    init(ledger: LedgerSession, title: String, action: String, identifier: String,
         finishTyping: @escaping () -> Void, prepare: @escaping () throws -> LedgerSession.Change,
         @ViewBuilder fields: @escaping () -> Fields) {
        self.ledger = ledger
        self.title = title
        self.action = action
        self.identifier = identifier
        self.finishTyping = finishTyping
        self.prepare = prepare
        self.fields = fields
    }

    var body: some View {
        NavigationStack {
            Form { fields() }
                .scrollContentBackground(.hidden)
                .background(Color.conversation)
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    Button(action, action: submit)
                        .buttonStyle(LedgerButtonStyle())
                        .accessibilityIdentifier(identifier)
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(.regularMaterial)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done", action: finishTyping).accessibilityIdentifier("finishTyping")
                    }
                }
                .disabled(saving || ledger.isBusy)
                .alert("Couldn’t save", isPresented: Binding(
                    get: { failure != nil }, set: { if !$0 { failure = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: { Text(failure ?? "") }
        }
        .interactiveDismissDisabled(saving)
        .modifier(PrivacyCover())
    }

    private func submit() {
        guard !saving, !ledger.isBusy else { return }
        finishTyping()
        saving = true
        Task {
            defer { saving = false }
            do {
                try await ledger.apply(prepare())
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
