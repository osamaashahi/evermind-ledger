import SwiftUI

/// A conversation is one view into the ledger. The daily total always
/// includes confirmed expenses from all chats and manual entries.
struct ConversationHeader: View {
    let snapshot: LedgerSnapshot
    let today: String
    let typing: Bool
    let showHistory: () -> Void
    let newChat: () -> Void
    let openLedger: () -> Void
    let spending: () -> Void
    let pending: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            Button(action: showHistory) {
                Image(systemName: "line.3.horizontal").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Chat history")
            .accessibilityIdentifier("chatHistory")
            title
            Spacer(minLength: 0)
            if snapshot.pendingCount > 0 && !typing {
                Button(action: pending) {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                        Text("\(snapshot.pendingCount)").monospacedDigit()
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .foregroundStyle(Color.accentColor)
                    .background(Color.accentColor.opacity(0.09), in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("\(snapshot.pendingCount) pending")
                .accessibilityHint("Find unfinished expenses")
                .accessibilityIdentifier("chatPendingCount")
            }
            Button(action: openLedger) {
                Image(systemName: "book.closed").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Open manual ledger")
            .accessibilityIdentifier("openLedger")
            Button(action: newChat) {
                Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
            }
            .accessibilityLabel("New chat")
            .accessibilityIdentifier("newChat")
        }
        .font(.title3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .buttonStyle(.plain)
        .padding(.horizontal, 9).padding(.vertical, 5)
    }

    @ViewBuilder private var title: some View {
        let name = snapshot.currentChatTitle
        let isEmpty = snapshot.currentChatMessages.isEmpty
        let label = (isEmpty && name == "New chat") ? "Evermind" : name
        if !snapshot.messages.isEmpty || !snapshot.purchases.isEmpty || !snapshot.pending.isEmpty {
            let amounts = todayAmounts
            Button(action: spending) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: label).font(.headline).lineLimit(1)
                    ViewThatFits(in: .horizontal) {
                        Text("Today · \(amounts)").fixedSize()
                        Text("Spent today").fixedSize()
                        Text("Today")
                    }
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Spent today, \(amounts)")
            .accessibilityHint("Show spending across all chats")
            .accessibilityIdentifier("chatToday")
        } else {
            Text(verbatim: label).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
        }
    }

    private var todayAmounts: String {
        guard let totals = try? snapshot.totals(on: today) else { return "Total unavailable" }
        if totals.isEmpty {
            return snapshot.currency.map { "\($0.code) \($0.formatted(0))" } ?? "0"
        }
        return totals.sorted { $0.key.code < $1.key.code }.map { currency, amount in
            "\(currency.code) \(currency.formatted(amount))"
        }.joined(separator: " · ")
    }
}
