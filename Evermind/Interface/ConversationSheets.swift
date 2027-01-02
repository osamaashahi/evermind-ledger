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
            .id(current.part.id)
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
    let advance: (() -> Void)?
    @State private var entry: ReviewEntry
    @State private var operation = UUID()
    @FocusState private var focus: EntryField?

    init(ledger: LedgerSession, message: ChatMessage, part: ChatPart, number: ChatInput?, advance: (() -> Void)?) {
        self.ledger = ledger
        self.message = message
        self.part = part
        self.number = number
        self.advance = advance
        _entry = State(initialValue: ReviewEntry(day: part.paidDay ?? message.input.day, item: part.item,
                                                amount: number?.text ?? "", quantity: localizedQuantity(part.quantity),
                                                format: number?.format ?? AmountFormat(),
                                                shop: part.shop ?? "", variety: part.variety ?? ""))
    }

    private var currency: LedgerCurrency? { message.currency ?? ledger.entryCurrency(for: message.input) }
    private var item: String { entry.item.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool {
        item != part.item || entry.quantity != localizedQuantity(part.quantity)
            || entry.day != (part.paidDay ?? message.input.day)
            || entry.shopLabel != part.shop || entry.varietyLabel != part.variety
    }
    private var detailsOnly: Bool { changed && entry.blankPrice }
    private var action: String {
        if detailsOnly { return "Save changes" }
        return currency == nil ? "Continue to currency" : "Save price"
    }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Enter price", action: action, identifier: "savePrice",
                         finishTyping: { focus = nil }, advance: detailsOnly ? nil : advance,
                         deletion: .eraseEntries([], pending: [part]),
                         canSave: !item.isEmpty && (!entry.blankPrice || detailsOnly), prepare: reply) {
            Section {
                TextField("Amount", text: $entry.amount, prompt: Text("Amount").foregroundColor(.journalMuted))
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: .amount)
                    .accessibilityLabel("Price for \(item.isEmpty ? part.item : item)")
                    .accessibilityIdentifier("priceInput")
                    .monospacedDigit()
                    .ledgerInput(focused: focus == .amount)
                if let currency {
                    LabeledContent("Currency", value: currency.code)
                    if let minor = try? entry.format.minorUnits(entry.amount, currency: currency) {
                        LabeledContent("To record", value: "\(currency.code) \(currency.formatted(minor))")
                            .font(.journal(.title3)).monospacedDigit()
                    }
                }
            } header: {
                Text("How much was \(item.isEmpty ? part.item : item)?").textCase(nil).font(.journal(.title2))
                    .foregroundStyle(Color.daybookInk)
            } footer: {
                if detailsOnly {
                    Text("This item will stay pending.").foregroundStyle(Color.journalBody)
                } else if currency == nil {
                    Text("Choose your currency next. Nothing counts until you confirm it.")
                        .foregroundStyle(Color.journalBody)
                } else if let currency = message.currency, currency != ledger.snapshot?.currency {
                    Text("This purchase keeps its original currency.").foregroundStyle(Color.journalBody)
                }
            }
            .ledgerRows()
            Section {
                if entry.quantity.isEmpty, let prior = QuantityReminder.lastQuantity(for: item, variety: entry.varietyLabel,
                                                                                    in: ledger.snapshot) {
                    Button("Use last quantity · \(localizedQuantity(prior))") {
                        entry.quantity = localizedQuantity(prior)
                    }.font(.subheadline).buttonStyle(.borderless)
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        LedgerFieldLabel(title: "Item")
                        TextField("Item", text: $entry.item)
                            .accessibilityIdentifier("pendingItem")
                            .focused($focus, equals: .item)
                            .submitLabel(.next)
                            .onSubmit { focus = .quantity }
                            .ledgerInput(focused: focus == .item)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        LedgerFieldLabel(title: quantityTitle(for: item), optional: true)
                        TextField("Quantity", text: $entry.quantity, prompt: Text(quantityPrompt(for: item)))
                            .accessibilityLabel(quantityTitle(for: item))
                            .accessibilityIdentifier("pendingQuantity")
                            .focused($focus, equals: .quantity)
                            .ledgerInput(focused: focus == .quantity)
                    }
                    PurchaseLabelFields(shop: $entry.shop, variety: $entry.variety, focus: $focus)
                    DatePicker("Purchase date", selection: Binding(
                        get: { PurchaseDay.date(entry.day) ?? .now },
                        set: { entry.day = PurchaseDay.key($0) }
                    ), in: ...PurchaseDay.pickerLimit(original: part.paidDay ?? message.input.day),
                               displayedComponents: .date)
                    LabeledContent("Original entry") { Text(verbatim: message.input.text).font(.journalItalic(.body)) }
                } label: {
                    VStack(alignment: .leading) {
                        Text("Edit details")
                        Text(entry.summary)
                            .font(.footnote).foregroundStyle(Color.journalBody)
                    }
                }
                .accessibilityIdentifier("pendingDetails")
            }
            .ledgerRows()
        }
        .onChange(of: entry) { _, _ in operation = UUID() }
        .task {
            guard number == nil else { return }
            await Task.yield()
            if !Task.isCancelled { focus = .amount }
        }
    }

    private func reply() throws -> LedgerSession.Change {
        guard part.messageID == message.id, part.needsPrice else { throw LedgerError.conflict }
        var details: PendingItemDetails?
        if changed {
            let edit = PendingItemDetails(item: item, quantity: try canonicalQuantity(entry.quantity, item: item),
                                          paidDay: entry.day, shop: entry.shopLabel, variety: entry.varietyLabel)
            try edit.validate()
            if detailsOnly { return .editPending(part, edit) }
            details = edit
        }
        if let currency {
            _ = try entry.format.minorUnits(entry.amount, currency: currency)
        } else {
            try entry.format.validate(entry.amount)
        }
        return .price(PriceReply(id: operation, part: part, amount: entry.amount,
                                 format: entry.format, details: details))
    }
}

struct MessageReviewSheet: View {
    let ledger: LedgerSession
    let message: ChatMessage
    @State private var entries: [ReviewEntry]
    @FocusState private var focus: Field?
    @FocusState private var labelFocus: EntryField?
    @State private var expandedLabels: UUID?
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
                        quantity: localizedQuantity(suggestion.quantity), format: suggestion.amount == nil ? AmountFormat() : message.input.format,
                        shop: suggestion.shop ?? "", variety: suggestion.variety ?? "")
        }
        let fields = entries ?? ConversationParser.reviewFields(message.input).map { hint in
            ReviewEntry(day: message.input.day, item: hint.item, amount: hint.amount ?? "",
                        quantity: localizedQuantity(hint.quantity), format: hint.amount == nil ? AmountFormat() : message.input.format,
                        shop: hint.shop ?? "", variety: hint.variety ?? "")
        }
        _entries = State(initialValue: fields.isEmpty ? [ReviewEntry(day: message.input.day)] : fields)
    }

    var body: some View {
        ConversationForm(ledger: ledger, title: "Expense details", action: buttonTitle,
                         identifier: "saveReview", finishTyping: { focus = nil; labelFocus = nil },
                         deletion: .eraseReview(message), canSave: canSave, prepare: review) {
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
                    if entry.format != AmountFormat(), let currency,
                       let minor = try? entry.format.minorUnits(entry.amount, currency: currency) {
                        LabeledContent("To record", value: "\(currency.code) \(currency.formatted(minor))")
                            .monospacedDigit()
                    }
                    DatePicker("Purchase date", selection: Binding(
                        get: { PurchaseDay.date(entry.day) ?? .now },
                        set: { $entry.day.wrappedValue = PurchaseDay.key($0) }
                    ), in: ...PurchaseDay.pickerLimit(original: message.input.day), displayedComponents: .date)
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
               let total = try? AmountFormat.total(priced.map { ($0.amount, $0.format) }, currency: currency) {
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
            if entry.blankPrice && !entry.canWait(on: message.input.day) { return .price(entry.id) }
        }
        return nil
    }

    private var guidance: String {
        if message.proposal?.modelSuggested == true { return "Suggested by Sumrise. Check the details before saving." }
        switch missingField {
        case .item(let id):
            return entries.first(where: { $0.id == id })?.amount.isEmpty == false
                ? "What did you buy?" : "Enter the item and total only if you paid for it."
        default:
            return priced.count == entries.count ? "Check the details before saving."
                : "Leave a price blank to add it later."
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
                HStack {
                    LedgerFieldLabel(title: quantityTitle(for: entry.wrappedValue.item), optional: true)
                    Spacer(minLength: 4)
                    Button {
                        focus = nil
                        labelFocus = nil
                        expandedLabels = expandedLabels == id ? nil : id
                    } label: {
                        Text(verbatim: expandedLabels == id ? "Hide details" : entry.wrappedValue.labelSummary)
                            .font(.footnote.weight(.medium))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    }.buttonStyle(.borderless)
                }
                TextField("Quantity", text: entry.quantity,
                          prompt: Text(quantityPrompt(for: entry.wrappedValue.item)).foregroundColor(.journalMuted))
                    .accessibilityLabel(quantityTitle(for: entry.wrappedValue.item))
                    .accessibilityIdentifier("reviewQuantity")
                    .focused($focus, equals: .quantity(id))
                    .ledgerInput(focused: focus == .quantity(id))
                if entry.wrappedValue.quantity.isEmpty,
                   let prior = QuantityReminder.lastQuantity(for: entry.wrappedValue.item,
                                                              variety: entry.wrappedValue.varietyLabel, in: ledger.snapshot) {
                    Button("Use last quantity · \(localizedQuantity(prior))") {
                        entry.quantity.wrappedValue = localizedQuantity(prior)
                    }.font(.footnote).buttonStyle(.borderless)
                }
            }
            if expandedLabels == id {
                PurchaseLabelFields(shop: entry.shop, variety: entry.variety, focus: $labelFocus)
            }
        }
        .textFieldStyle(.plain)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var priced: [ReviewEntry] {
        entries.filter { !$0.blankPrice }
    }

    private var canSave: Bool {
        !entries.isEmpty && entries.allSatisfy { !$0.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var buttonTitle: String {
        if priced.isEmpty { return "Save as pending" }
        if currency == nil { return "Continue to currency" }
        if priced.count < entries.count { return "Save \(priced.count) · \(entries.count - priced.count) pending" }
        return priced.count == 1 ? "Save expense" : "Save \(priced.count) expenses"
    }

    private func review() throws -> LedgerSession.Change {
        if let currency {
            for entry in priced { _ = try entry.format.minorUnits(entry.amount, currency: currency) }
        }
        if let proposal = message.proposal, proposal.entries.count == entries.count,
           zip(proposal.entries, entries).allSatisfy({ source, entry in
               source.item == entry.item && (source.amount ?? "") == entry.amount &&
                   source.shop == entry.shopLabel && source.variety == entry.varietyLabel &&
                   localizedQuantity(source.quantity) == entry.quantity &&
                   (source.amount == nil || entry.format == proposal.format) && entry.day == proposal.day
           }) {
            return .confirmProposal(proposal)
        }
        let items = try entries.map { entry -> ReviewedExpense in
            if let source = entry.source, entry.canWait(on: message.input.day) {
                return .unpriced(source)
            }
            let quantity = try canonicalQuantity(entry.quantity, item: entry.item)
            if entry.blankPrice {
                return .manualPending(PendingItemDetails(item: entry.item.trimmingCharacters(in: .whitespacesAndNewlines),
                                                        quantity: quantity, paidDay: entry.day,
                                                        shop: entry.shopLabel, variety: entry.varietyLabel))
            }
            let draft = PurchaseDraft(id: entry.id, item: entry.item.trimmingCharacters(in: .whitespacesAndNewlines),
                                      amount: entry.amount, format: entry.format, paidDay: entry.day, quantity: quantity,
                                      shop: entry.shopLabel, variety: entry.varietyLabel)
            if let currency {
                _ = try draft.minorUnits(in: currency)
            } else {
                try draft.validate()
            }
            return .priced(draft)
        }
        return .review(message.id, items)
    }
}

private struct ReviewEntry: Identifiable, Equatable {
    let id = UUID()
    var source: ChatEntry? = nil

    var blankPrice: Bool { amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func canWait(on originalDay: String) -> Bool {
        guard let source else { return false }
        return source.amount == nil && blankPrice && item == source.item && day == originalDay
            && quantity == localizedQuantity(source.quantity)
            && source.shop == shopLabel && source.variety == varietyLabel
    }

    func rate(in currency: LedgerCurrency) -> String? {
        guard let parsed = LedgerQuantity.entered(quantity, decimalSeparator: AmountFormat().decimalSeparator, item: item),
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
    var shop = ""
    var variety = ""
    var labelSummary: String {
        let labels = [shopLabel, varietyLabel].compactMap { $0 }
        return labels.isEmpty ? "Shop/Brand & variety" : labels.joined(separator: " · ")
    }
    var shopLabel: String? { PurchaseDraft.trimmedLabel(shop) }
    var varietyLabel: String? { PurchaseDraft.trimmedLabel(variety) }
    var summary: String {
        [quantity, variety, shop, dayLabel(day, today: PurchaseDay.key(.now))]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ConversationForm<Fields: View>: View {
    let ledger: LedgerSession
    let title: String
    let action: String
    let identifier: String
    let finishTyping: () -> Void
    let advance: (() -> Void)?
    let deletion: LedgerSession.JournalChange
    let canSave: Bool
    let prepare: () throws -> LedgerSession.Change
    let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?

    init(ledger: LedgerSession, title: String, action: String, identifier: String,
         finishTyping: @escaping () -> Void, advance: (() -> Void)? = nil,
         deletion: LedgerSession.JournalChange, canSave: Bool = true, prepare: @escaping () throws -> LedgerSession.Change,
         @ViewBuilder fields: @escaping () -> Fields) {
        self.ledger = ledger
        self.title = title
        self.action = action
        self.identifier = identifier
        self.finishTyping = finishTyping
        self.advance = advance
        self.deletion = deletion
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
                                .disabled(!canSave)
                                .accessibilityIdentifier("saveNextPrice")
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(Color.conversation)
                    .overlay(alignment: .top) { Divider().overlay(Color.journalRule) }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(identifier == "saveReview" ? "Close" : "Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .destructiveAction) {
                        Button(role: .destructive, action: delete) {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel(identifier == "saveReview" ? "Delete draft" : "Delete pending expense")
                        .accessibilityIdentifier("deleteDraft")
                    }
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

    private func delete() {
        guard !saving, !ledger.isBusy else { return }
        finishTyping()
        saving = true
        let generation = ledger.generation
        Task {
            defer { saving = false }
            guard ledger.generation == generation else { return }
            do {
                try await ledger.replaceJournal(deletion)
                dismiss()
            } catch { failure = error.localizedDescription }
        }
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
