import SwiftUI

struct JournalActions: View {
    let snapshot: LedgerSnapshot
    @Binding var text: String
    let input: ChatInput
    let sending: Bool
    let entryCurrency: LedgerCurrency?
    let focus: FocusState<Bool>.Binding
    let today: String
    let destinationDay: String
    let showDate: Bool
    let moveDraft: () -> Void
    let submit: () -> Void
    let manual: () -> Void
    let asking: Bool
    let ask: () -> Void
    let example: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let ready = !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let intent: JournalIntent = asking ? .question :
            (ready ? JournalIntent.resolve(input, known: snapshot.knownNames) : .expense)
        let date = intent != .expense || input.day == today ? "" : dayLabel(input.day, today: "") + " · "
        let label = sending ? "Working…" : (asking ? "Ask about spending" : (ready ? date + action(intent) : "Enter an expense or question"))
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        VStack(spacing: 0) {
            if intent == .expense && showsExpenseDate { expenseDate }
            composer(ready: ready, label: label, shape: shape)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.daybookInk)
        .disabled(sending)
        .padding(.horizontal, 14)
        .padding(.top, 8).padding(.bottom, heightClass == .compact ? 4 : 10)
        .background {
            Color.conversation.onTapGesture { focus.wrappedValue = false }
        }
    }

    private var showsExpenseDate: Bool {
        guard showDate || input.day != PurchaseDay.key(.now) || input.day != destinationDay else { return false }
        if DaybookLanguage.offer(input) != nil { return false }
        switch ConversationParser.journalRoute(input, known: snapshot.knownNames) {
        case .query, .number: return false
        default: return true
        }
    }

    private var expenseDate: some View {
        let today = PurchaseDay.key(.now)
        return HStack {
            Text("Expense date · \(dayLabel(input.day, today: today))")
                .foregroundStyle(Color.journalBody)
                .accessibilityIdentifier("composerDate")
            Spacer()
            if input.day != destinationDay && !focus.wrappedValue {
                Button("Move to \(dayLabel(destinationDay, today: today))", action: moveDraft)
                    .foregroundStyle(Color.accentColor).frame(minHeight: 44)
                    .accessibilityIdentifier("moveDraft")
            }
        }
        .font(.footnote.weight(.medium))
        .padding(.bottom, 5)
        .overlay {
            if focus.wrappedValue {
                Color.clear.contentShape(Rectangle()).onTapGesture { focus.wrappedValue = false }
                    .accessibilityHidden(true)
            }
        }
    }

    private func composer(ready: Bool, label: String, shape: RoundedRectangle) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            Button(action: asking && ready ? ask : manual) {
                if asking && ready {
                    HStack(spacing: 4) {
                        Text("Ask").font(.subheadline.weight(.medium))
                        Image(systemName: "xmark").font(.caption.bold())
                    }
                    .foregroundStyle(Color.journalOnAction)
                    .padding(.horizontal, 9).frame(minHeight: 36)
                    .background(Color.journalAction, in: RoundedRectangle(cornerRadius: 9))
                    .frame(minHeight: 44).contentShape(Rectangle())
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.daybookInk)
                        .frame(width: 36, height: 36)
                        .background(Color.journalPale, in: RoundedRectangle(cornerRadius: 9))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
            }
            .accessibilityLabel(asking && ready ? "Exit Ask" : "New expense")
            .accessibilityIdentifier(asking && ready ? "exitAsk" : "newExpense")
            TextField("Log a purchase or ask…", text: $text,
                      prompt: Text(asking ? "What did I spend on coffee?" : "Log a purchase or ask…").foregroundColor(.journalMuted), axis: .vertical)
                .font(.callout)
                .foregroundStyle(Color.daybookInk)
                .lineLimit(1...(typeSize.isAccessibilitySize || heightClass == .compact ? 2 : 4))
                .focused(focus).autocorrectionDisabled().textInputAutocapitalization(.never)
                // Return separates purchases. Only the inline arrow submits the list.
                .submitLabel(.return)
                .padding(.vertical, 10).frame(minHeight: 44)
                .accessibilityIdentifier("expenseInput")
            if ready || sending {
                Button(action: submit) {
                    Group {
                        if sending {
                            ProgressView().tint(Color.journalOnAction)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Color.journalOnAction)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(Color.journalAction, in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(label).accessibilityIdentifier("saveTyped")
            } else {
                Button(action: ask) {
                    Text("Ask").font(.subheadline.weight(.semibold))
                        .foregroundStyle(asking ? Color.journalOnAction : Color.daybookInk).padding(.horizontal, 13)
                        .frame(minHeight: 36).background(asking ? Color.journalAction : Color.journalPale, in: RoundedRectangle(cornerRadius: 9))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(asking ? "Exit Ask" : "Ask \(EvermindApp.displayName)")
                .accessibilityIdentifier("askEvermind")
                .contextMenu {
                    let last = snapshot.purchases.first { $0.quantity != nil } ?? snapshot.purchases.first
                    Button("Last price for \(last?.item ?? "milk")") {
                        example("How much did I pay for \(last?.item ?? "milk") last time?")
                    }
                    Button("Today’s spending") { example("How much did I spend today?") }
                    Button("Yesterday’s spending") { example("What did I spend yesterday?") }
                    Button("This month’s spending") { example("How much did I spend this month?") }
                }
            }
        }
        .padding(3)
        .background {
            shape.fill(Color.paper).shadow(color: .black.opacity(0.12), radius: 12, y: 5)
        }
        .overlay { shape.strokeBorder(focus.wrappedValue ? Color.accentColor : Color.journalRule).allowsHitTesting(false) }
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

    private func action(_ intent: JournalIntent) -> String {
        if let offer = DaybookLanguage.offer(input) {
            let name = [offer.item, offer.variety].compactMap { $0 }.joined(separator: " · ")
            return "Compare \(name) · \(offer.amount) for \(offer.quantity)"
        }
        if intent == .ambiguous { return "Choose search or expense" }
        if intent == .question {
            let question = ChatInput(text: input.text, day: today, format: input.format, currency: input.currency)
            return preview(for: JournalIntent.lookup(question, known: snapshot.knownNames))
        }
        switch ConversationParser.journalRoute(input, known: snapshot.knownNames) {
        case .entries(let entries):
            var saving: [String] = []
            var waiting: [String] = []
            for entry in entries {
                let label = [entry.item, entry.variety, entry.shop].compactMap { $0 }.joined(separator: " · ")
                let name = (entry.quantity.map { localizedQuantity($0) + " " } ?? "") + label
                if let amount = entry.amount {
                    if let currency = entryCurrency, let value = try? input.format.minorUnits(amount, currency: currency) {
                        saving.append("\(name) \(currency.code) \(currency.formatted(value))")
                    } else {
                        saving.append("\(name) \(amount)")
                    }
                } else { waiting.append(name) }
            }
            var actions: [String] = []
            if !saving.isEmpty {
                let verb = entryCurrency == nil ? "Choose currency for" : "Save"
                actions.append("\(verb) \(saving.joined(separator: ", "))")
            }
            if !waiting.isEmpty { actions.append("Add price later for \(waiting.joined(separator: ", "))") }
            return actions.joined(separator: " · ")
        case .query: return "Check each item and amount"
        case .number: return "Choose an expense"
        case .interpret: return "Check details"
        case .review: return "Check details"
        }
    }
}
