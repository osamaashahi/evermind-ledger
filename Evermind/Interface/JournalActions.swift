import SwiftUI

struct JournalActions: View {
    let snapshot: LedgerSnapshot
    @Binding var text: String
    let input: ChatInput
    let sending: Bool
    let focus: FocusState<Bool>.Binding
    let submit: () -> Void
    let manual: () -> Void
    let ask: () -> Void

    @Binding var editing: Bool

    var body: some View {
        VStack(spacing: 10) {
            if editing {
                HStack(spacing: 12) {
                    TextField("Tea 180, bread 80", text: $text, axis: .vertical)
                        .lineLimit(1...4).focused(focus)
                        .font(.body).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityLabel("Expense").accessibilityIdentifier("expenseInput")
                        .ledgerInput(focused: focus.wrappedValue)
                        .contentShape(Rectangle())
                        .simultaneousGesture(TapGesture().onEnded { focus.wrappedValue = true })
                        .task {
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            focus.wrappedValue = true
                        }
                    Button("Cancel") { text = ""; editing = false; focus.wrappedValue = false }
                        .frame(minHeight: 44).foregroundStyle(Color.journalBody)
                }
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let date = input.day == PurchaseDay.key(.now) ? "" : dayLabel(input.day, today: "") + " · "
                    Button(action: submit) {
                        Text(verbatim: sending ? "Saving…" : date + action)
                    }.buttonStyle(LedgerButtonStyle()).accessibilityIdentifier("saveTyped")
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        manualButton
                        typeButton.fixedSize()
                        askButton.fixedSize()
                    }
                    VStack {
                        manualButton
                        HStack(spacing: 24) { typeButton; askButton }
                    }
                }
            }
        }
        .foregroundStyle(Color.daybookInk)
        .disabled(sending)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Color.conversation)
    }

    private var manualButton: some View {
        Button("New expense", action: manual).buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("newExpense")
    }

    private var typeButton: some View {
        Button("Type") { editing = true }.frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Type expense").accessibilityIdentifier("typeExpense")
    }

    private var askButton: some View {
        Button("Ask", action: ask).frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Ask \(EvermindApp.displayName)").accessibilityIdentifier("askEvermind")
    }

    private func preview(for query: SpendingQuery) -> String {
        guard let scope = SpendingFilter(question: query) else { return "Clarify question" }
        let operation: String
        switch query.metric {
        case .total: operation = "Total"
        case .list: operation = "List"
        case .count: operation = "Count"
        case .exists: operation = "Find purchases"
        case .average: operation = "Average"
        case .largest: operation = "Largest"
        case .smallest: operation = "Smallest"
        case .first: operation = "First"
        case .latest: operation = "Latest"
        case .unitPrice: operation = "Compare unit prices"
        case .compare:
            guard let other = query.against, let second = SpendingFilter(question: other.query)
            else { return "Clarify question" }
            return "Check spending · \(scope.comparisonLabel) vs \(second.comparisonLabel)"
        case .clarify: return "Clarify question"
        }
        return "Check spending · \(operation) · \(scope.comparisonLabel)"
    }

    private var action: String {
        if let offer = DaybookLanguage.offer(input) {
            return "Compare \(offer.item) · \(offer.amount) for \(offer.quantity)"
        }
        switch ConversationParser.journalRoute(input, known: snapshot.knownNames) {
        case .entries(let entries):
            var saving: [String] = []
            var waiting: [String] = []
            for entry in entries {
                let name = (entry.quantity.map { localizedQuantity($0) + " " } ?? "") + entry.item
                if let amount = entry.amount {
                    if let currency = input.currency, let value = try? input.format.minorUnits(amount, currency: currency) {
                        saving.append("\(name) \(currency.code) \(currency.formatted(value))")
                    } else {
                        saving.append("\(name) \(amount)")
                    }
                } else { waiting.append(name) }
            }
            var actions: [String] = []
            if !saving.isEmpty {
                let verb = input.currency == nil ? "Choose currency for" : "Save"
                actions.append("\(verb) \(saving.joined(separator: ", "))")
            }
            if !waiting.isEmpty { actions.append("Add price later for \(waiting.joined(separator: ", "))") }
            return actions.joined(separator: " · ")
        case .query(let query): return preview(for: query)
        case .number: return "Choose an expense"
        case .interpret: return "Check details"
        case .review: return "Check details"
        }
    }
}
