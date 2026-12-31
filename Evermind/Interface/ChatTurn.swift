import SwiftUI

enum ConversationSheet: Identifiable {
    case currency, about, spending, allSpending, manual, book, dates, ask, recent
    case compare(Purchase, PurchaseDraft)
    case edit(Purchase), source(Purchase)
    case price(ChatMessage, ChatPart, ChatMessage?)
    case review(ChatMessage)

    var id: String {
        switch self {
        case .manual: return "manual"
        case .book: return "book"
        case .allSpending: return "allSpending"
        case .dates: return "dates"
        case .ask: return "ask"
        case .recent: return "recent"
        case .compare(_, let draft): return "compare-\(draft.id)"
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
    let answerReady: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var allSaved: Bool {
        !message.parts.isEmpty && message.parts.allSatisfy { part in
            guard let id = part.operationID else { return false }
            return payments[id] != nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SentMessage(message: message, posted: allSaved)
                .padding(.leading, typeSize.isAccessibilitySize ? 10 : 42)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Group {
                if let query = message.query {
                    ChatAnswer(ledger: ledger, messageID: message.id, query: query, answerReady: answerReady)
                        .replyBubble()
                } else if message.state == .discarded || message.state == .linked {
                    response.padding(.leading, 6)
                } else {
                    response.replyBubble()
                }
            }
            .padding(.trailing, typeSize.isAccessibilitySize ? 8 : 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var response: some View {
        switch message.state {
        case .received:
            VStack(alignment: .leading) {
                Text("This message didn’t finish saving.").font(.headline)
                Text("Try again, or dismiss it if you’ve already added the expense.")
                    .font(.subheadline).foregroundStyle(.secondary)
                actions {
                    Button("Retry") { change(.send(message.input)) }
                    dismissButton
                }
            }
        case .processing, .review:
            if let hint = ConversationParser.suggestedCurrency(message.input),
               let currency = message.currency, currency != hint {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Check the currency").font(.headline)
                    Text("This message says \(hint.code). Your first choice was \(currency.code). Nothing was added. Check your default before entering it again.")
                        .foregroundStyle(.secondary)
                    actions {
                        Button("View currency") { present(.about) }
                        dismissButton
                    }
                }
            } else if let hint = ConversationParser.suggestedCurrency(message.input),
               let pending = snapshot.messages.currencyHint(for: snapshot.pending), pending != hint {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Which currency did you use?").font(.headline)
                    Text("This message says \(hint.code). Finish choosing the currency for your waiting \(pending.code) expenses first.")
                        .foregroundStyle(.secondary)
                    actions {
                        Button("Choose currency") { present(.currency) }
                        dismissButton
                    }
                }
            } else if message.suggestionAttempt != nil {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                        Text("Checking expense…")
                            .font(.headline)
                            .accessibilityIdentifier("checkingExpense")
                    }
                    Text("You’ll review it before anything is saved.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    actions {
                        Button("Enter manually") { present(.review(message)) }
                            .fontWeight(.semibold).accessibilityIdentifier("manualWhileChecking")
                        dismissButton
                    }
                }
            } else if let proposal = message.proposal {
                ExpenseDraftCard(proposal: proposal, today: today, snapshot: snapshot,
                                 confirm: { change(.confirmProposal(proposal)) },
                                 edit: { present(.review(message)) },
                                 cancel: { change(.discardChat(message.id)) })
                    .disabled(ledger.isBusy)
            } else {
                manualReview
            }
        case .number:
            VStack(alignment: .leading, spacing: 6) {
                Text("Which expense is this for?").font(.headline)
                if snapshot.chatWaitingForPrice.isEmpty {
                    Text("No prices are missing in this chat. Send the item with the amount, like Coffee 4.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.chatWaitingForPrice) { part in
                        if let original = snapshot.currentChatMessages.first(where: { $0.id == part.messageID }) {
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
                dismissButton.buttonStyle(ReplyActionStyle())
            }
        case .discarded:
            Label("Dismissed", systemImage: "minus.circle").font(.footnote).foregroundStyle(.secondary)
        case .linked:
            Label("Price linked", systemImage: "link").font(.footnote).foregroundStyle(.secondary)
        case .posted:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(message.parts) { part in
                    if part.id != message.parts.first?.id { Divider().padding(.vertical, 3) }
                    if part.discarded {
                        Text("\(part.item) · Discarded").foregroundStyle(.secondary)
                    } else if part.needsPrice {
                        priceCard(part)
                    } else if let id = part.operationID, let purchase = payments[id] {
                        saved(purchase)
                    } else if let draft = snapshot.pending.first(where: { $0.id == part.operationID }) {
                        awaitingConfirmation(draft)
                    } else if let id = part.operationID, let versions = snapshot.editHistory[id],
                              let last = versions.last {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Undone · \(last.item) · \(last.price)").foregroundStyle(.secondary)
                            ExpenseChanges(current: last, history: versions, identifier: "undonePrevious-\(last.item)")
                        }
                    } else {
                        Text("\(part.item) · Undone").foregroundStyle(.secondary)
                    }
                }
            }
        case .question:
            Text("Couldn’t read the saved question.")
        }
    }

    private var manualReview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Was this a purchase?").font(.headline)
            Text(reason).font(.subheadline).foregroundStyle(.secondary)
            actions {
                Button("Enter details") { present(.review(message)) }
                    .fontWeight(.semibold).accessibilityIdentifier("reviewMessage")
                dismissButton
            }
        }
    }

    private var reason: String {
        let input = message.input
        if input.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") {
            return "Nothing was added. Try asking “How much did I spend today?”"
        }
        return "Enter what you paid, or dismiss this message."
    }

    private var dismissButton: some View {
        Button("Dismiss", role: .destructive) { change(.discardChat(message.id)) }
            .accessibilityIdentifier("dismissMessage")
    }

    private func actions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 18))
        return layout { content() }.buttonStyle(ReplyActionStyle())
    }

    private struct ReplyActionStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(configuration.role == .destructive ? Color.secondary : Color.accentColor)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.55 : 1)
        }
    }

    private func priceCard(_ part: ChatPart) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("What did you pay for \(part.item)?")
                    .font(.headline).accessibilityIdentifier("needsPrice-\(part.item)")
            }
            actions {
                Button { present(.price(message, part, nil)) } label: {
                    Text("Enter price")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .foregroundStyle(Color.white)
                        .background(Color.actionBlue, in: Capsule())
                }
                .accessibilityLabel("Enter price for \(part.item)")
                .accessibilityIdentifier("price-\(part.item)")
                Button("Discard", role: .destructive) { change(.discardCard(part)) }
                    .accessibilityLabel("Discard \(part.item)")
                    .accessibilityIdentifier("discard-\(part.item)")
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func saved(_ purchase: Purchase) -> some View {
        let versions = snapshot.editHistory[purchase.id] ?? []
        let originalPrice = message.earlierInputPrice(for: versions.first ?? purchase)
        let prices = ExpensePrices(current: purchase, history: versions, entered: originalPrice)
        let corrected = !versions.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                present(.source(purchase))
            } label: {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: purchase.item).fontWeight(.medium).fixedSize()
                        Spacer(minLength: 0)
                        prices.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: purchase.item).fontWeight(.medium)
                        prices
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: prices.spokenSummary))
            .accessibilityHint("Inspect the original message and history")
            .accessibilityIdentifier("saved-\(purchase.item)")
            if let rate = purchase.unitPriceLabel {
                Text([purchase.quantity, rate].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            ExpenseChanges(current: purchase, history: versions, identifier: "previous-\(purchase.item)")
                .padding(.bottom, 4)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 4))
            layout {
                HStack(spacing: 5) {
                    Image(systemName: corrected ? "clock.arrow.circlepath" : "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(corrected ? "Updated" : "Saved")
                    if purchase.paidDay != message.input.day {
                        Text("· \(dayLabel(purchase.paidDay, today: today))")
                    }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: 0) {
                    Button { present(.edit(purchase)) } label: {
                        Image(systemName: "pencil")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Edit \(purchase.item), \(purchase.price)")
                    .accessibilityIdentifier("edit-\(purchase.item)")
                    Button { undo(purchase) } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Undo \(purchase.item), \(purchase.price)")
                    .accessibilityIdentifier("undo-\(purchase.item)")
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .padding(.trailing, -9)
            }
        }
        .padding(.vertical, -8)
    }

    private func awaitingConfirmation(_ draft: PurchaseDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(draft.item) · \(draft.amount)").font(.headline)
            Text("Choose a currency to finish saving this purchase.").foregroundStyle(.secondary)
            actions {
                Button("Choose currency") { present(.currency) }
                Button("Discard", role: .destructive) { change(.discard(draft.id)) }
                    .accessibilityLabel("Discard \(draft.item)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
