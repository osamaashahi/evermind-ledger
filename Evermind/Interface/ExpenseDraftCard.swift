import SwiftUI

/// The original message stays above this card. Only the priced lines in the
/// displayed proposal can be presented for currency selection or saved.
struct ExpenseDraftCard: View {
    let proposal: ExpenseProposal
    let today: String
    let snapshot: LedgerSnapshot
    let entryCurrency: LedgerCurrency?
    let confirm: () -> Void
    let edit: () -> Void
    let cancel: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var missing: [ChatEntry] { proposal.entries.filter { $0.amount == nil } }

    var body: some View {
        let total = Result { try proposal.total() }
        VStack(alignment: .leading, spacing: 12) {
            metadata
            if !missing.isEmpty {
                Text(missing.count == 1 ? "What did you pay for \(missing[0].item)?" : "What did you pay for each item?")
                    .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                    .accessibilityAddTraits(.isHeader)
            }
            if proposal.pricedCount > 0 || proposal.entries.count > 1 {
                amounts(total: try? total.get())
            }
            if proposal.pricedCount > 0 && !missing.isEmpty {
                Text("Only priced items count. You can add the rest later.")
                    .font(.subheadline).foregroundStyle(Color.journalPending)
            }
            if case .failure(let error) = total {
                Text(error.localizedDescription).font(.subheadline).foregroundStyle(Color.accentColor)
                otherActions
            } else {
                controls
            }
        }
        .foregroundStyle(Color.daybookInk)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metadata: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            if proposal.modelSuggested {
                Text("Suggested by \(EvermindApp.displayName)")
                    .fontWeight(.medium)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("modelSuggested")
            } else {
                Text("Check expense").font(.journal(.title2)).foregroundStyle(Color.daybookInk)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(dayLabel(proposal.day, today: today))
                .font(.journalMeta(.caption)).tracking(0.7).textCase(.uppercase)
                .foregroundStyle(Color.accentColor)
        }
        .font(.footnote)
    }

    // A single priced item doubles as the total. Show every original price
    // if its currency or precision prevents a valid total.
    private func amounts(total: String?) -> some View {
        let single = proposal.entries.count == 1 && total != nil
        return VStack(alignment: .leading, spacing: 12) {
            if !single {
                ForEach(proposal.entries.indices, id: \.self) { index in
                    let entry = proposal.entries[index]
                    row(lineName(entry)) {
                        if let price = proposal.price(for: entry) {
                            Text(verbatim: price).font(.journal(.title3)).monospacedDigit()
                        } else {
                            Text("Price needed").font(.subheadline).foregroundStyle(Color.journalPending)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    unitPrice(entry)
                }
            }
            if let total {
                if !single { Rectangle().fill(Color.journalRule).frame(height: 1) }
                let label = single ? lineName(proposal.entries[0]) : (missing.isEmpty ? "Total" : "Subtotal")
                row(label) {
                    Text(verbatim: total)
                        .font(.journal(.title2)).monospacedDigit()
                        .accessibilityIdentifier("draftTotal")
                }
                .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                if single { unitPrice(proposal.entries[0]) }
            }
        }
    }

    @ViewBuilder private func unitPrice(_ entry: ChatEntry) -> some View {
        if let quantity = entry.quantity.flatMap(LedgerQuantity.parse), let currency = proposal.currency,
           let amount = entry.amount, let minor = try? proposal.format.minorUnits(amount, currency: currency),
           let price = quantity.unitPrice(amountMinor: minor, currency: currency) {
            Text(verbatim: comparisonLabel(price, entry: entry))
                .font(.footnote).foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("draftRate")
        }
    }

    private func comparisonLabel(_ price: LedgerUnitPrice, entry: ChatEntry) -> String {
        let key = LedgerPriceSeries.Key(name: entry.item, currency: price.currency, per: price.per, variety: entry.variety)
        let series = LedgerPriceSeries.groups(in: snapshot).first { $0.id == key }
        guard let prior = series?.records.first(where: { $0.purchase.paidDay <= proposal.day }) else {
            return price.label
        }
        let atShop = prior.purchase.shop.map { " at " + $0 } ?? ""
        return price.label + " · Previously " + prior.price.formatted(prior.price.minorPerUnit) + atShop
    }

    private func lineName(_ entry: ChatEntry) -> String {
        [entry.item, entry.variety, entry.shop, entry.quantity.map { localizedQuantity($0) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func row<Price: View>(_ label: String, @ViewBuilder price: () -> Price) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: label).fixedSize()
                JournalLeader()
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
        VStack(spacing: 2) {
            primaryAction
            otherActions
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
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(Color.journalOnAction)
                .background(Color.journalAction, in: RoundedRectangle(cornerRadius: 10))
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
                Text("Delete")
                    .frame(minHeight: 44)
                    .foregroundStyle(Color.journalMuted)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("dismissMessage")
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
    }

    private var actionTitle: String {
        if proposal.pricedCount == 0 { return proposal.entries.count == 1 ? "Enter price" : "Enter prices" }
        if proposal.currency == nil {
            guard let entryCurrency else { return "Choose currency" }
            return "Save expense in \(entryCurrency.code)"
        }
        return proposal.pricedCount == 1 ? "Save expense" : "Save \(proposal.pricedCount) expenses"
    }
}
