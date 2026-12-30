import SwiftUI

struct ChatComposer: View {
    let snapshot: LedgerSnapshot
    @Binding var text: String
    let input: ChatInput
    let sending: Bool
    let focus: FocusState<Bool>.Binding
    let submit: () -> Void
    let manual: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let ready = !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let label = sending ? "Sending…" : (ready ? action : "Send message")
        let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)

        VStack(spacing: 8) {
            // The arrow can commit shorthand. Keep the action visible even
            // when the draft is too long to fit in the text field.
            if ready || sending {
                preview(label)
                    .padding(.horizontal, 14)
            }

            HStack(alignment: .bottom, spacing: 3) {
                leadingButton
                TextField("Expense or question", text: $text, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...(typeSize.isAccessibilitySize || heightClass == .compact ? 2 : 4))
                    .focused(focus)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                    .onSubmit { focus.wrappedValue = false }
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("chatInput")
                sendButton(label, ready: ready)
            }
            .padding(5)
            .background {
                shape.fill(Color.chatSurface)
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(0.09)).allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, heightClass == .compact ? 4 : 10)
        .background(Color.chatCanvas)
    }

    // Reuse the same slot so the text and send arrow stay put as the
    // keyboard opens. The toolbar still offers the ledger while typing.
    private var leadingButton: some View {
        let typing = focus.wrappedValue
        return Button {
            if typing { focus.wrappedValue = false }
            else { manual() }
        } label: {
            Image(systemName: typing ? "keyboard.chevron.compact.down" : "plus")
                .font(.system(size: typing ? 17 : 19, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.06), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(typing ? "Dismiss keyboard" : "Enter an expense manually")
    }

    private func preview(_ label: String) -> some View {
        let limit: CGFloat = heightClass == .compact ? 60 : 112
        let copy = Text(verbatim: label)
            .font(.footnote.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .vertical) {
            copy
            ScrollView { copy.padding(.trailing, 8) }
                .frame(height: limit)
                .scrollIndicators(.visible)
        }
        .frame(maxHeight: limit)
        .accessibilityHidden(true) // The arrow reads the complete preview.
    }

    private func sendButton(_ label: String, ready: Bool) -> some View {
        let active = ready || sending
        return Button(action: submit) {
            Group {
                if sending {
                    ProgressView().tint(Color.white)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(active ? Color.white : Color.secondary)
                }
            }
            .frame(width: 36, height: 36)
            .background(active ? Color.actionBlue : Color.primary.opacity(0.08), in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .disabled(!ready)
        .accessibilityLabel(label)
        .accessibilityIdentifier("sendMessage")
    }

    /// A follow-up may omit both the item and the dates. Show the actual
    /// resolved scope before Send, including both sides of a comparison.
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
        case .compare:
            guard let other = query.against, let second = SpendingFilter(question: other.query)
            else { return "Clarify question" }
            return "Check spending · \(scope.comparisonLabel) vs \(second.comparisonLabel)"
        case .clarify: return "Clarify question"
        }
        return "Check spending · \(operation) · \(scope.comparisonLabel)"
    }

    private var action: String {
        let recent = snapshot.currentChatMessages.suffix(2)
        switch ConversationParser.route(input, known: snapshot.knownNames,
                                        previous: recent.last?.query, earlier: recent.dropLast().last?.query) {
        case .entries(let entries):
            var saving: [String] = []
            var waiting: [String] = []
            for entry in entries {
                if let amount = entry.amount {
                    if let currency = input.currency, let value = try? input.format.minorUnits(amount, currency: currency) {
                        saving.append("\(entry.item) \(currency.code) \(currency.formatted(value))")
                    } else {
                        saving.append("\(entry.item) \(amount)")
                    }
                } else { waiting.append(entry.item) }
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
        case .interpret: return "Review expenses"
        case .review: return "Review message"
        }
    }
}
