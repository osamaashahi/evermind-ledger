import SwiftUI

/// Keep the latest price prominent. Move the old price above it when a
/// large amount or Dynamic Type makes the pair too wide for one line.
struct ExpensePrices: View {
    let current: Purchase
    let history: [Purchase]

    private var previous: Purchase? { ExpenseEdits(current, history: history).previousPrice }

    var spokenSummary: String {
        if let old = previous { return "Updated \(current.item) from \(old.price) to \(current.price)" }
        return "Saved \(current.item) for \(current.price)"
    }

    var body: some View {
        let old = previous
        let earlier = old?.price
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let earlier {
                    PreviousPrice(value: earlier).font(.subheadline).fixedSize()
                    Text("→").font(.subheadline).foregroundStyle(Color.journalBody)
                }
                price.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                if let earlier {
                    Text("Previously \(earlier)").font(.subheadline).foregroundStyle(Color.journalBody)
                }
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
