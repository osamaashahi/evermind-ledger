import SwiftUI

enum ConversationSheet: Identifiable {
    case currency, about, spending, allSpending, manual, book, trends, dates
    case compare(Purchase, PurchaseDraft, readOnly: Bool)
    case suggestedExpense(ChatInput, String)
    case quantities(ChatInput, [ChatEntry], [QuantityReminder])
    case edit(Purchase)
    case price(ChatMessage, ChatPart, ChatInput?)
    case result(String, SpendingQuery)
    case review(ChatMessage)

    var id: String {
        switch self {
        case .manual: return "manual"
        case .suggestedExpense(let input, _): return "suggested-\(input.id)"
        case .quantities(let input, _, _): return "quantities-\(input.id)"
        case .book: return "book"
        case .trends: return "trends"
        case .allSpending: return "allSpending"
        case .dates: return "dates"
        case .result: return "result"
        case .compare(_, let draft, _): return "compare-\(draft.id)"
        case .currency: return "currency"
        case .about: return "about"
        case .spending: return "spending"
        case .edit(let item): return "edit-\(item.revision)"
        case .price(_, let part, _): return "price-\(part.id)"
        case .review(let message): return "review-\(message.id)"
        }
    }
}

extension ChatMessage {
    /// Keep interrupted writes and currency conflicts on their recovery screens.
    func canEditDirectly(in snapshot: LedgerSnapshot) -> Bool {
        guard state == .review || state == .processing, suggestionAttempt == nil,
              !ConversationParser.hasMixedCurrencies(input) else { return false }
        guard let hint = input.currencyHint else { return true }
        if let currency, currency != hint { return false }
        if let pending = snapshot.messages.currencyHint(for: snapshot.pending), pending != hint { return false }
        return true
    }
}

struct PendingDetails: View {
    let ledger: LedgerSession
    let snapshot: LedgerSnapshot
    let message: ChatMessage
    let today: String
    let present: (ConversationSheet) -> Void
    let change: (LedgerSession.Change) -> Void
    let discard: () -> Void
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
                Text("Try again, or delete it if you’ve already added the expense.")
                    .font(.subheadline).foregroundStyle(Color.journalBody)
                actions {
                    Button("Retry") { change(.journalDetails(message.input)) }
                    dismissButton
                }
            }
        case .processing, .review:
            if ConversationParser.hasMixedCurrencies(message.input) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Check the currencies").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                    Text("Enter purchases in each currency separately. Nothing was added.")
                        .foregroundStyle(Color.journalBody)
                    actions { dismissButton }
                }
            } else if let hint = message.input.currencyHint,
               let currency = message.currency, currency != hint {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Check the currency").font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                    Text("This entry says \(hint.code). Your first choice was \(currency.code). Nothing was added.")
                        .foregroundStyle(Color.journalBody)
                    actions {
                        if let code = message.recoverableCurrency?.code {
                            Button("Review in \(code)") { change(.recoverDraftCurrency(message)) }
                                .accessibilityIdentifier("recoverDraftCurrency")
                        } else {
                            Button("View currency") { present(.about) }
                        }
                        dismissButton
                    }
                }
            } else if let hint = message.input.currencyHint,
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
            } else if let attempt = message.suggestionAttempt {
                VStack(alignment: .leading, spacing: 6) {
                    if ledger.suggestionFailed(attempt) {
                        Text("Couldn’t save a suggestion.").font(.journal(.title3))
                            .foregroundStyle(Color.daybookInk)
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small).accessibilityHidden(true)
                            Text("Checking expense…")
                                .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                                .accessibilityIdentifier("checkingExpense")
                        }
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
                                 entryCurrency: ledger.entryCurrency(for: message.input),
                                 confirm: { change(.confirmProposal(proposal)) },
                                 edit: { present(.review(message)) },
                                 cancel: discard)
                    .disabled(ledger.isBusy)
            } else {
                ProgressView("Opening details…")
            }
        case .number, .discarded, .linked, .posted, .question:
            EmptyView()
        }
    }

    private var dismissButton: some View {
        Button("Delete", role: .destructive, action: discard)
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
