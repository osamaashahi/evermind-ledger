import SwiftUI

/// Keep the latest price prominent. Move the old price above it when a
/// large amount or Dynamic Type makes the pair too wide for one line.
struct ExpensePrices: View {
    let current: Purchase
    let history: [Purchase]
    var entered: String?

    private var previous: Purchase? { ExpenseEdits(current, history: history).previousPrice }

    var spokenSummary: String {
        if let old = previous { return "Updated \(current.item) from \(old.price) to \(current.price)" }
        if let entered { return "Saved \(current.item) for \(current.price), originally entered \(entered)" }
        return "Saved \(current.item) for \(current.price)"
    }

    var body: some View {
        let old = previous
        let earlier = old.map { $0.currency.formatted($0.amountMinor) } ?? entered
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let earlier { PreviousPrice(value: earlier).font(.subheadline).fixedSize() }
                price.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                if let earlier { PreviousPrice(value: earlier).font(.subheadline) }
                price
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spokenSummary))
    }

    private var price: some View {
        Text(verbatim: current.price).font(.journal(.headline))
            .foregroundStyle(Color.daybookInk)
    }
}

struct ExpenseChanges: View {
    let current: Purchase
    let history: [Purchase]
    let identifier: String

    var body: some View {
        let edits = ExpenseEdits(current, history: history)
        let date = edits.previousDay.map { dayLabel($0, today: "") }
        let details = [edits.previousItem, edits.previousQuantity, date].compactMap { $0 }
        if !details.isEmpty {
            Text(verbatim: "Previously " + details.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(Color.journalBody)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        }
    }
}
