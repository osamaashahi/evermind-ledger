import SwiftUI

/// Offer a deliberate next step only when working through the Pending list.
/// Each price has a fresh field, operation ID and original purchase date.
struct PendingPriceFlow: View {
    let ledger: LedgerSession
    let message: ChatMessage
    let part: ChatPart
    let number: ChatInput?
    let batch: Bool
    @State private var selection: Target?

    private struct Target {
        let message: ChatMessage
        let part: ChatPart
    }

    var body: some View {
        let current = selection ?? Target(message: message, part: part)
        PriceSheet(ledger: ledger, message: current.message, part: current.part, number: number,
                   advance: advance(after: current))
    }

    private func advance(after current: Target) -> (() -> Void)? {
        guard batch, number == nil, current.message.currency != nil,
              let snapshot = ledger.snapshot else { return nil }
        let remaining: [Target] = Daybook(snapshot).unfinished.flatMap(\.entries).compactMap { entry in
            guard case .missing(let message, let part) = entry, message.currency != nil else { return nil }
            return Target(message: message, part: part)
        }
        guard remaining.count > 1, let index = remaining.firstIndex(where: { $0.part.id == current.part.id })
        else { return nil }
        let next = remaining[(index + 1) % remaining.count]
        return { selection = next }
    }
}

private struct PriceSheet: View {
    let ledger: LedgerSession
    let message: ChatMessage
    let part: ChatPart
    let number: ChatInput?
    @State private var amount = ""
    @State private var format = AmountFormat()
    @State private var operation = UUID()
    @FocusState private var typing: Bool

    let advance: (() -> Void)?
    private var currency: LedgerCurrency? { message.currency ?? ledger.entryCurrency(for: message.input) }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Enter price", action: currency == nil
                         ? "Continue to currency" : "Save price", identifier: "savePrice",
                         finishTyping: { typing = false }, advance: saveAndAdvance, prepare: reply) {
            Section {
                Text(verbatim: message.input.text)
                    .font(.journalItalic(.title3))
                LabeledContent("Purchase date", value: dayLabel(message.input.day, today: ""))
                if let quantity = part.quantity {
                    LabeledContent("Quantity", value: localizedQuantity(quantity))
                }
            } header: {
                Text("Original entry").ledgerSectionLabel()
            }
            .ledgerRows()
            Section {
                if let number {
                    LabeledContent("Amount", value: number.text)
                        .monospacedDigit().accessibilityIdentifier("priceInput")
                } else {
                    TextField("Amount", text: $amount, prompt: Text("Amount").foregroundColor(.journalMuted))
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .accessibilityLabel("Price for \(part.item)")
                        .accessibilityIdentifier("priceInput")
                        .onChange(of: amount) { _, _ in operation = UUID() }
                        .monospacedDigit()
                        .ledgerInput(focused: typing)
                }
                if let currency {
                    LabeledContent("Currency", value: currency.code)
                    if let minor = try? replyFormat.minorUnits(replyAmount, currency: currency) {
                        LabeledContent("To record", value: "\(currency.code) \(currency.formatted(minor))")
                            .font(.journal(.title3)).monospacedDigit()
                    }
                }
            } header: {
                Text("How much was \(part.item)?").textCase(nil).font(.journal(.title2))
                    .foregroundStyle(Color.daybookInk)
            } footer: {
                if currency == nil {
                    Text("Choose your currency next. Nothing counts until you confirm it.")
                        .foregroundStyle(Color.journalBody)
                } else if let currency = message.currency, currency != ledger.snapshot?.currency {
                    Text("This purchase keeps its original currency.").foregroundStyle(Color.journalBody)
                }
            }
            .ledgerRows()
        }
        .task(id: part.id) {
            guard number == nil else { return }
            // Reuse the same field and let the form re-enable after a save.
            await Task.yield()
            if !Task.isCancelled { typing = true }
        }
    }

    private var saveAndAdvance: (() -> Void)? {
        guard let advance else { return nil }
        return {
            // Invoked only after the previous price has been committed.
            amount = ""
            format = AmountFormat()
            operation = UUID()
            advance()
        }
    }

    // An explicitly selected number must stay attached to its original text
    // and captured number format, even if the device settings have changed.
    private var replyAmount: String { number?.text ?? amount }
    private var replyFormat: AmountFormat { number?.format ?? format }

    private func reply() throws -> LedgerSession.Change {
        guard part.messageID == message.id, part.needsPrice else { throw LedgerError.conflict }
        if let currency = message.currency {
            _ = try replyFormat.minorUnits(replyAmount, currency: currency)
        } else {
            try replyFormat.validate(replyAmount)
        }
        return .price(PriceReply(id: operation, part: part, amount: replyAmount,
                                 format: replyFormat))
    }
}

struct MessageReviewSheet: View {
    let ledger: LedgerSession
    let message: ChatMessage
    @State private var entries: [ReviewEntry]
    @FocusState private var focus: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var currency: LedgerCurrency? { message.currency ?? ledger.entryCurrency(for: message.input) }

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
        let fields = entries ?? ConversationParser.reviewFields(message.input).map { hint in
            ReviewEntry(day: message.input.day, item: hint.item, amount: hint.amount ?? "",
                        quantity: localizedQuantity(hint.quantity), format: hint.amount == nil ? AmountFormat() : message.input.format)
        }
        _entries = State(initialValue: fields.isEmpty ? [ReviewEntry(day: message.input.day)] : fields)
    }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Expense details", action: buttonTitle,
                         identifier: "saveReview", finishTyping: { focus = nil }, canSave: missingField == nil, prepare: review) {
            Section {
                Text(verbatim: message.input.text)
                    .font(.journalItalic(.title3))
            } header: {
                Text("Original entry").ledgerSectionLabel()
            } footer: {
                Text(guidance)
                    .foregroundStyle(Color.journalBody)
            }
            .ledgerRows()
            ForEach($entries) { $entry in
                Section {
                    reviewFields($entry)
                    if let currency, let label = entry.rate(in: currency) {
                        Text(verbatim: label).font(.footnote).foregroundStyle(Color.accentColor)
                    }
                    if entry.canWait(on: message.input.day) {
                        Text("Leave this price blank to add it later.")
                            .font(.footnote).foregroundStyle(Color.journalPending)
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
                    if entries.count > 1 {
                        Button("Remove item", role: .destructive) {
                            focus = nil
                            let id = entry.id
                            entries.removeAll { $0.id == id }
                        }
                        .accessibilityLabel("Remove \(entry.item.isEmpty ? "item" : entry.item)")
                    }
                }
                .ledgerRows()
            }
            if entries.count > 1,
               let total = try? AmountFormat.total(priced.map { ($0.amount, $0.format) }, currency: message.currency) {
                LabeledContent(priced.count == entries.count ? "Total" : "Subtotal", value: total)
                    .font(.journal(.title2)).monospacedDigit()
                    .accessibilityIdentifier("reviewTotal")
                    .ledgerRows()
            }
            Button {
                let entry = ReviewEntry(day: message.input.day)
                entries.append(entry)
                focus = .item(entry.id)
            } label: {
                Label("Add another item", systemImage: "plus.circle")
            }
            .accessibilityIdentifier("addReviewItem")
            .ledgerRows()
        }
        .task {
            await Task.yield()
            if !Task.isCancelled { focus = missingField }
        }
    }

    private var missingField: Field? {
        for entry in entries {
            if entry.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .item(entry.id) }
            if entry.amount.isEmpty && !entry.canWait(on: message.input.day) { return .price(entry.id) }
        }
        return nil
    }

    private var guidance: String {
        if message.proposal?.modelSuggested == true { return "Suggested by Sumrise. Check the details before saving." }
        switch missingField {
        case .item(let id):
            return entries.first(where: { $0.id == id })?.amount.isEmpty == false
                ? "What did you buy?" : "Enter the item and total only if you paid for it."
        case .price(let id):
            let name = entries.first(where: { $0.id == id })?.item ?? "this item"
            return "How much did you pay for \(name)?"
        default: return "Check the details before saving."
        }
    }

    private func reviewFields(_ entry: Binding<ReviewEntry>) -> some View {
        let id = entry.wrappedValue.id
        let amountLabel = currency.map { "Amount (\($0.code))" } ?? "Amount"
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
        return VStack(alignment: .leading, spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    LedgerFieldLabel(title: "Item")
                    TextField("Item", text: entry.item)
                        .accessibilityIdentifier("reviewItem")
                        .focused($focus, equals: .item(id))
                        .submitLabel(.next)
                        .onSubmit { focus = entry.wrappedValue.amount.isEmpty ? .price(id) : missingField }
                        .ledgerInput(focused: focus == .item(id))
                }
                VStack(alignment: .leading, spacing: 6) {
                    LedgerFieldLabel(title: amountLabel)
                    TextField("Amount", text: entry.amount)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel(amountLabel)
                        .accessibilityIdentifier("reviewAmount")
                        .focused($focus, equals: .price(id))
                        .monospacedDigit()
                        .ledgerInput(focused: focus == .price(id))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                LedgerFieldLabel(title: "Quantity", optional: true)
                TextField("Quantity", text: entry.quantity, prompt: Text("e.g. 6, \(LedgerQuantity.examples())").foregroundColor(.journalMuted))
                    .accessibilityLabel("Quantity")
                    .accessibilityIdentifier("reviewQuantity")
                    .focused($focus, equals: .quantity(id))
                    .ledgerInput(focused: focus == .quantity(id))
            }
        }
        .textFieldStyle(.plain)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var priced: [ReviewEntry] {
        entries.filter { !$0.canWait(on: message.input.day) }
    }

    private var buttonTitle: String {
        if priced.isEmpty { return "Add price later" }
        if currency == nil { return "Continue to currency" }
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
        guard let parsed = LedgerQuantity.entered(quantity, decimalSeparator: AmountFormat().decimalSeparator),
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
    let advance: (() -> Void)?
    let canSave: Bool
    let prepare: () throws -> LedgerSession.Change
    let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?

    init(ledger: LedgerSession, title: String, action: String, identifier: String,
         finishTyping: @escaping () -> Void, advance: (() -> Void)? = nil,
         canSave: Bool = true, prepare: @escaping () throws -> LedgerSession.Change,
         @ViewBuilder fields: @escaping () -> Fields) {
        self.ledger = ledger
        self.title = title
        self.action = action
        self.identifier = identifier
        self.finishTyping = finishTyping
        self.advance = advance
        self.canSave = canSave
        self.prepare = prepare
        self.fields = fields
    }

    var body: some View {
        NavigationStack {
            Form { fields() }
                .ledgerList(title)
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 2) {
                        Button(action) { submit() }
                            .buttonStyle(LedgerButtonStyle())
                            .disabled(!canSave)
                            .accessibilityIdentifier(identifier)
                        if let advance {
                            Button("Save & next") { submit(then: advance) }
                                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                                .accessibilityIdentifier("saveNextPrice")
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(Color.conversation)
                    .overlay(alignment: .top) { Divider().overlay(Color.journalRule) }
                }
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
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .interactiveDismissDisabled(saving)
        .modifier(PrivacyCover())
    }

    private func submit(then next: (() -> Void)? = nil) {
        guard !saving, !ledger.isBusy else { return }
        if next == nil { finishTyping() }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await ledger.apply(prepare())
                if let next { next() } else { dismiss() }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
