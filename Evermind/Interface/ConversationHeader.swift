import SwiftUI

/// Keep the balance subordinate to the conversation. The full breakdown is
/// always one tap away, including on phones too narrow for all the amounts.
struct ConversationHeader: View {
    let snapshot: LedgerSnapshot
    let today: String
    let typing: Bool
    let openLedger: () -> Void
    let about: () -> Void
    let spending: () -> Void
    let pending: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Wordmark(inConversation: true)
                Spacer(minLength: 4)
                Button(action: openLedger) {
                    Image(systemName: "book.closed").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Open manual ledger")
                .accessibilityIdentifier("openLedger")
                Button(action: about) {
                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel("About this ledger")
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.leading, 20).padding(.trailing, 10)
            .padding(.vertical, 4)

            if !typing && (!snapshot.messages.isEmpty || !snapshot.purchases.isEmpty || !snapshot.pending.isEmpty) {
                summary
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
                Divider()
            }
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        let count = snapshot.pendingCount
        let totals = todayAmounts
        let amounts = totals.joined(separator: " · ")
        return HStack(spacing: 10) {
            Button(action: spending) {
                HStack(spacing: 7) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) {
                            Text("Spent today").foregroundStyle(.secondary)
                            Text(amounts).fontWeight(.semibold).monospacedDigit()
                        }.fixedSize()
                        Text("Today · \(amounts)").fontWeight(.semibold).monospacedDigit().fixedSize()
                        if totals.count <= 2 {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Spent today").font(.caption).foregroundStyle(.secondary)
                                Text(totals.joined(separator: "\n")).fontWeight(.semibold).monospacedDigit()
                            }.fixedSize()
                        } else {
                            Text("Today · \(totals.count) currencies").fixedSize()
                        }
                        Text("Spent today").fixedSize()
                        Image(systemName: "chart.bar.fill")
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Spent today, \(amounts)")
            .accessibilityHint("View today's expenses or change the dates")
            .accessibilityIdentifier("chatToday")

            Spacer(minLength: 0)
            if count > 0 {
                Button(action: pending) {
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                        ViewThatFits(in: .horizontal) {
                            Text("\(count) pending").fixedSize()
                            Text("\(count)")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.pine)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color.nectar.opacity(0.86), in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("\(count) pending")
                .accessibilityHint("Go to the first unfinished entry")
                .accessibilityIdentifier("chatPendingCount")
            }
        }
    }

    private var todayAmounts: [String] {
        guard let totals = try? snapshot.totals(on: today) else { return ["Total unavailable"] }
        if totals.isEmpty {
            return [snapshot.currency.map { "\($0.code) \($0.formatted(0))" } ?? "0"]
        }
        return totals.sorted { $0.key.code < $1.key.code }.map { currency, amount in
            "\(currency.code) \(currency.formatted(amount))"
        }
    }
}
