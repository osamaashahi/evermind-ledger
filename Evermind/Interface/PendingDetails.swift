import SwiftUI

enum ConversationSheet: Identifiable {
    case currency, about, spending, allSpending, manual, book, dates, ask
    case compare(Purchase, PurchaseDraft)
    case edit(Purchase)
    case price(ChatMessage, ChatPart, ChatInput?)
    case result(String, SpendingQuery)
    case review(ChatMessage)

    var id: String {
        switch self {
        case .manual: return "manual"
        case .book: return "book"
        case .allSpending: return "allSpending"
        case .dates: return "dates"
        case .ask: return "ask"
        case .result: return "result"
        case .compare(_, let draft): return "compare-\(draft.id)"
        case .currency: return "currency"
        case .about: return "about"
        case .spending: return "spending"
        case .edit(let item): return "edit-\(item.revision)"
        case .price(_, let part, _): return "price-\(part.id)"
        case .review(let message): return "review-\(message.id)"
        }
    }
}

struct PendingDetails: View {
    let ledger: LedgerSession
    let snapshot: LedgerSnapshot
    let message: ChatMessage
    let today: String
    let present: (ConversationSheet) -> Void
    let change: (LedgerSession.Change) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: message.input.text).font(.journalItalic(.title3))
                .foregroundStyle(Color.journalBody)
            response
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var response: some View {
        switch message.state {
        case .received:
            VStack(alignment: .leading) {
                Text("This entry didn’t finish saving.").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                Text("Try again, or dismiss it if you’ve already added the expense.")
                    .font(.subheadline).foregroundStyle(Color.journalBody)
                actions {
                    Button("Retry") { change(.journalDetails(message.input)) }
                    dismissButton
                }
            }
        case .processing, .review:
            if let hint = ConversationParser.suggestedCurrency(message.input),
               let currency = message.currency, currency != hint {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Check the currency").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                    Text("This entry says \(hint.code). Your first choice was \(currency.code). Nothing was added. Check your default before entering it again.")
                        .foregroundStyle(Color.journalBody)
                    actions {
                        Button("View currency") { present(.about) }
                        dismissButton
                    }
                }
            } else if let hint = ConversationParser.suggestedCurrency(message.input),
               let pending = snapshot.messages.currencyHint(for: snapshot.pending), pending != hint {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Which currency did you use?").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                    Text("This entry says \(hint.code). Finish choosing the currency for your waiting \(pending.code) expenses first.")
                        .foregroundStyle(Color.journalBody)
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
                            .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                            .accessibilityIdentifier("checkingExpense")
                    }
                    Text("You’ll review it before anything is saved.")
                        .font(.subheadline).foregroundStyle(Color.journalBody)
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
        case .number, .discarded, .linked, .posted, .question:
            EmptyView()
        }
    }

    private var manualReview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add expense details").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
            Text(reason).font(.subheadline).foregroundStyle(Color.journalBody)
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
        return "Enter the item and price, or dismiss this entry."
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
                .foregroundStyle(configuration.role == .destructive ? Color.journalMuted : Color.accentColor)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.55 : 1)
        }
    }
}
