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

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let ready = !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let date = input.day == PurchaseDay.key(.now) ? "" : dayLabel(input.day, today: "") + " · "
        let label = sending ? "Working…" : (ready ? date + action : "Enter an expense or question")
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        VStack(spacing: 7) {
            HStack(alignment: .bottom, spacing: 3) {
                Button(action: manual) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.daybookInk)
                        .frame(width: 36, height: 36)
                        .background(Color.journalPale, in: RoundedRectangle(cornerRadius: 9))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("New expense").accessibilityIdentifier("newExpense")
                TextField("Log a purchase or ask…", text: $text,
                          prompt: Text("Log a purchase or ask…").foregroundColor(.journalMuted), axis: .vertical)
                    .font(.callout)
                    .foregroundStyle(Color.daybookInk)
                    .lineLimit(1...(typeSize.isAccessibilitySize || heightClass == .compact ? 2 : 4))
                    .focused(focus).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.done).onSubmit { focus.wrappedValue = false }
                    .padding(.vertical, 10).frame(minHeight: 44)
                    .accessibilityIdentifier("expenseInput")
                if ready || sending {
                    Button { text = "" } label: {
                        Image(systemName: "xmark").font(.footnote)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Clear input")
                } else {
                    Button(action: ask) {
                        Text("Ask").font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.daybookInk).padding(.horizontal, 13)
                            .frame(minHeight: 36).background(Color.journalPale, in: RoundedRectangle(cornerRadius: 9))
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Ask \(EvermindApp.displayName)").accessibilityIdentifier("askEvermind")
                }
            }
            .padding(.leading, 3).padding(.trailing, 7).padding(.vertical, 3)
            .background {
                shape.fill(Color.paper).shadow(color: .black.opacity(0.12), radius: 12, y: 5)
            }
            .overlay { shape.strokeBorder(focus.wrappedValue ? Color.accentColor : Color.journalRule).allowsHitTesting(false) }

            if ready || sending {
                let limit: CGFloat = heightClass == .compact ? 60 : 112
                HStack(spacing: 8) {
                    let copy = Text(verbatim: label)
                        .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // A scrollable long receipt cannot double as a commit button.
                    ViewThatFits(in: .vertical) {
                        Button(action: submit) { copy.contentShape(Rectangle()) }
                        ScrollView { copy.padding(.trailing, 8) }
                            .frame(height: limit).scrollIndicators(.visible)
                    }
                    .frame(maxHeight: limit)
                    .accessibilityHidden(true)
                    Button(action: submit) {
                        Group {
                            if sending { ProgressView().tint(Color.journalOnAction) }
                            else { Image(systemName: "arrow.right").font(.headline) }
                        }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(label).accessibilityIdentifier("saveTyped")
                }
                .padding(.leading, 16).padding(.trailing, 3).padding(.vertical, 2)
                .foregroundStyle(Color.journalOnAction)
                .background(Color.journalAction, in: RoundedRectangle(cornerRadius: 10))
                .disabled(!ready)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.daybookInk)
        .disabled(sending)
        .padding(.horizontal, 14)
        .padding(.top, 8).padding(.bottom, heightClass == .compact ? 4 : 10)
        .background(Color.conversation)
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
