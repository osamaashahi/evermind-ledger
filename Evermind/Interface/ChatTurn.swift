import SwiftUI

enum ConversationSheet: Identifiable {
    case currency, about, spending
    case edit(Purchase), source(Purchase)
    case price(ChatMessage, ChatPart, ChatMessage?)
    case review(ChatMessage)

    var id: String {
        switch self {
        case .currency: return "currency"
        case .about: return "about"
        case .spending: return "spending"
        case .edit(let item): return "edit-\(item.revision)"
        case .source(let item): return "source-\(item.revision)"
        case .price(_, let part, _): return "price-\(part.id)"
        case .review(let message): return "review-\(message.id)"
        }
    }
}

struct ChatTurn: View {
    let ledger: LedgerSession
    let snapshot: LedgerSnapshot
    let message: ChatMessage
    let payments: [UUID: Purchase]
    let today: String
    let present: (ConversationSheet) -> Void
    let change: (LedgerSession.Change) -> Void
    let undo: (Purchase) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Spacer(minLength: 25)
                Text(verbatim: message.input.text)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 18))
            }
            if let query = message.query {
                ChatAnswer(ledger: ledger, query: query)
            } else {
                response
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    @ViewBuilder private var response: some View {
        switch message.state {
        case .received:
            VStack(alignment: .leading) {
                Text("Interrupted before saving").font(.headline)
                Text("Retry this message or dismiss it if you’ve already entered a replacement.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("Retry") { change(.send(message.input)) }.frame(minHeight: 44)
                    Spacer()
                    dismissButton
                }
            }
        case .processing:
            VStack(alignment: .leading, spacing: 4) {
                ProgressView("Checking on this device…")
                HStack {
                    if let attempt = message.attempt {
                        Button("Stop and review") { change(.finishChat(message.id, attempt, nil)) }
                    }
                    Spacer()
                    dismissButton
                }
            }
        case .review:
            VStack(alignment: .leading, spacing: 5) {
                Label("Needs review", systemImage: "pencil.circle").font(.headline)
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Button("Review") { present(.review(message)) }
                        .fontWeight(.semibold).accessibilityIdentifier("reviewMessage")
                    if case .interpret = ConversationParser.parse(message.input) {
                        Button("Retry") { change(.retryChat(message.id)) }
                    }
                    Spacer()
                    dismissButton
                }
                .frame(minHeight: 44)
            }
        case .number:
            VStack(alignment: .leading, spacing: 6) {
                Text("Which expense is this for?").font(.headline)
                if snapshot.waitingForPrice.isEmpty {
                    Text("No expense is waiting for a price. Send an item with the amount.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.waitingForPrice) { part in
                        if let original = snapshot.messages.first(where: { $0.id == part.messageID }) {
                            Button {
                                present(.price(original, part, message))
                            } label: {
                                VStack(alignment: .leading) {
                                    Text("\(part.item) · \(dayLabel(original.input.day, today: today))")
                                    Text(verbatim: original.input.text).font(.caption).foregroundStyle(.secondary)
                                }
                                .multilineTextAlignment(.leading).frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("target-\(part.item)")
                        }
                    }
                }
                dismissButton
            }
        case .discarded:
            Text("Dismissed · No expense added").font(.subheadline).foregroundStyle(.secondary)
        case .linked:
            Text("Price linked to the original expense").font(.subheadline).foregroundStyle(.secondary)
        case .posted:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(message.parts) { part in
                    if part.id != message.parts.first?.id { Divider() }
                    if part.discarded {
                        Text("\(part.item) · Discarded").foregroundStyle(.secondary)
                    } else if part.needsPrice {
                        priceCard(part)
                    } else if let id = part.operationID, let purchase = payments[id] {
                        saved(purchase)
                    } else if let draft = snapshot.pending.first(where: { $0.id == part.operationID }) {
                        awaitingConfirmation(draft)
                    } else {
                        Text("\(part.item) · Undone").foregroundStyle(.secondary)
                    }
                }
            }
        case .question:
            Text("Couldn’t read the saved question.")
        }
    }

    private var reason: String {
        let input = message.input
        if case .interpret = ConversationParser.parse(input) {
            return "I couldn’t verify this purchase on your device. Review it to save, or try again."
        }
        if input.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") {
            return "Try /today or /spent milk, bread. No money was added."
        }
        if ConversationParser.suggestedEntry(input) != nil {
            return "Confirm this new item name and price. You can use the full name next time."
        }
        return "Nothing saved. Check the item and full price of each purchase."
    }

    private var dismissButton: some View {
        Button("Dismiss", role: .destructive) { change(.discardChat(message.id)) }
            .frame(minHeight: 44).accessibilityIdentifier("dismissMessage")
    }

    private func priceCard(_ part: ChatPart) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("How much was the \(part.item)?", systemImage: "clock")
                .font(.headline).accessibilityIdentifier("needsPrice-\(part.item)")
            HStack(spacing: 20) {
                Button("Enter price") { present(.price(message, part, nil)) }
                    .fontWeight(.semibold).frame(minHeight: 44)
                    .accessibilityIdentifier("price-\(part.item)")
                Button("Discard", role: .destructive) { change(.discardCard(part)) }
                    .frame(minHeight: 44).accessibilityIdentifier("discard-\(part.item)")
            }
        }
        .padding(.top, 5)
    }

    private func saved(_ purchase: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                present(.source(purchase))
            } label: {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    Text("\(purchase.item) saved").font(.headline).multilineTextAlignment(.leading)
                    Spacer()
                    Text(purchase.price).fontWeight(.semibold).monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Inspect the original message and history")
            .accessibilityIdentifier("saved-\(purchase.item)")
            HStack(spacing: 16) {
                Text(dayLabel(purchase.paidDay, today: today)).foregroundStyle(.secondary)
                Spacer()
                Button("Edit") { present(.edit(purchase)) }.frame(minWidth: 44, minHeight: 44)
                Button("Undo") { undo(purchase) }.frame(minWidth: 44, minHeight: 44)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    private func awaitingConfirmation(_ draft: PurchaseDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(draft.item) · \(draft.amount)").font(.headline)
            HStack {
                Button("Choose currency") { present(.currency) }.frame(minHeight: 44)
                Spacer()
                Button("Discard", role: .destructive) { change(.discard(draft.id)) }.frame(minHeight: 44)
            }
        }
    }
}
