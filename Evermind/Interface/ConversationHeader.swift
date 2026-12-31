import SwiftUI

/// The toolbar opens the live ledger. Earlier replies keep their own totals.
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
        HStack(spacing: 0) {
            // Keep the title centered when the last pending item is resolved.
            HStack(spacing: 0) {
                icon("line.3.horizontal", action: showHistory)
                    .accessibilityLabel("Chat history")
                    .accessibilityIdentifier("chatHistory")
                if snapshot.pendingCount > 0 && !typing { pendingButton }
            }
            .frame(width: 88, alignment: .leading)

            title.frame(maxWidth: .infinity)

            icon("book.pages", action: openLedger)
                .accessibilityLabel("Back to \(EvermindApp.displayName)")
                .accessibilityIdentifier("openLedger")
            icon("square.and.pencil", action: newChat)
                .accessibilityLabel("New chat")
                .accessibilityIdentifier("newChat")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(Color.daybookInk)
        .background(Color.conversation)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.journalRule).frame(height: 1) }
    }

    private func icon(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    private var pendingButton: some View {
        Button(action: pending) {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                Text(snapshot.pendingCount > 99 ? "99+" : String(snapshot.pendingCount))
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 5).padding(.vertical, 6)
            .foregroundStyle(Color.journalPending)
            .background(Color.journalPendingFill, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.journalPendingBorder) }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(snapshot.pendingCount) pending")
        .accessibilityHint("Find unfinished expenses")
        .accessibilityIdentifier("chatPendingCount")
    }

    @ViewBuilder private var title: some View {
        let name = snapshot.currentChatTitle
        let isEmpty = snapshot.currentChatMessages.isEmpty
        let label = (isEmpty && name == "New chat") ? EvermindApp.displayName : name
        let heading = Text(verbatim: label).font(.journal(.title3)).lineLimit(1)
        if !snapshot.messages.isEmpty || !snapshot.purchases.isEmpty || !snapshot.pending.isEmpty {
            let amounts = todayAmounts
            Button(action: spending) {
                VStack(spacing: 2) {
                    heading
                    HStack(spacing: 4) {
                        ViewThatFits(in: .horizontal) {
                            Text("Today so far · \(amounts)").fixedSize()
                            Text("Today · \(amounts)").fixedSize()
                            Text("Spent today").fixedSize()
                            Text("Today").lineLimit(1)
                        }
                        .font(.journalMeta(.caption)).monospacedDigit()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Spent today, \(amounts)")
            .accessibilityValue(Text(verbatim: label))
            .accessibilityHint("Show current spending across all chats")
            .accessibilityIdentifier("chatToday")
        } else {
            heading.accessibilityAddTraits(.isHeader)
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
