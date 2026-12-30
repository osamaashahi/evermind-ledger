import SwiftUI

/// The original message stays above this card. Only the priced lines in the
/// displayed proposal can be presented for currency selection or saved.
struct ExpenseDraftCard: View {
    let proposal: ExpenseProposal
    let today: String
    let confirm: () -> Void
    let edit: () -> Void
    let cancel: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var missing: [ChatEntry] { proposal.entries.filter { $0.amount == nil } }

    var body: some View {
        let total = Result { try proposal.total() }
        VStack(alignment: .leading, spacing: 14) {
            metadata
            if !missing.isEmpty {
                Text(missing.count == 1 ? "What did you pay for \(missing[0].item)?" : "What did you pay for each item?")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            if proposal.pricedCount > 0 || proposal.entries.count > 1 {
                amounts(total: try? total.get())
            }
            if proposal.pricedCount > 0 && !missing.isEmpty {
                Text("Only priced items count. You can add the rest later.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if case .failure(let error) = total {
                Text(error.localizedDescription).font(.subheadline).foregroundStyle(.red)
                otherActions
            } else {
                controls
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14))
                .allowsHitTesting(false)
        }
    }

    private var metadata: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            if proposal.modelSuggested {
                Text("Suggested by Evermind")
                    .fontWeight(.medium)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("modelSuggested")
            } else {
                Text("Draft").fontWeight(.medium)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(dayLabel(proposal.day, today: today))
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    // A single priced item doubles as the total. Show every original price
    // if its currency or precision prevents a valid total.
    private func amounts(total: String?) -> some View {
        let single = proposal.entries.count == 1 && total != nil
        return VStack(alignment: .leading, spacing: 12) {
            if !single {
                ForEach(proposal.entries.indices, id: \.self) { index in
                    let entry = proposal.entries[index]
                    row(entry.item) {
                        if let price = proposal.price(for: entry) {
                            Text(verbatim: price).monospacedDigit()
                        } else {
                            Text("Price needed").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let total {
                if !single { Divider() }
                let label = single ? proposal.entries[0].item : (missing.isEmpty ? "Total" : "Subtotal")
                row(label) {
                    Text(verbatim: total)
                        .monospacedDigit()
                        .accessibilityIdentifier("draftTotal")
                }
                .font(.headline)
            }
        }
    }

    private func row<Price: View>(_ label: String, @ViewBuilder price: () -> Price) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: label).fixedSize()
                Spacer(minLength: 8)
                price().fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: label)
                price()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                primaryAction
                otherActions
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                primaryAction
                otherActions
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
    }

    private var primaryAction: some View {
        let unpriced = proposal.pricedCount == 0
        return Button(action: unpriced ? edit : confirm) {
            Text(actionTitle)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .foregroundStyle(Color.conversation)
                .background(Color.primary, in: Capsule())
        }
        .accessibilityIdentifier(unpriced ? "editDraft" : "confirmDraft")
    }

    private var otherActions: some View {
        let unpriced = proposal.pricedCount == 0
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Button(action: unpriced ? confirm : edit) {
                Text(unpriced ? "Add price later" : (missing.isEmpty ? "Edit" : "Edit prices"))
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(Color.accentColor)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier(unpriced ? "confirmDraft" : "editDraft")
            Button(role: .destructive, action: cancel) {
                Text("Dismiss")
                    .frame(minHeight: 44)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("dismissMessage")
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
    }

    private var actionTitle: String {
        if proposal.pricedCount == 0 { return proposal.entries.count == 1 ? "Enter price" : "Enter prices" }
        if proposal.currency == nil { return "Choose currency" }
        return proposal.pricedCount == 1 ? "Save expense" : "Save \(proposal.pricedCount) expenses"
    }
}
