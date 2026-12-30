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
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "doc.text").accessibilityHidden(true)
                if proposal.modelSuggested {
                    Text("Suggested by Evermind")
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("modelSuggested")
                } else {
                    Text("Draft").fontWeight(.semibold)
                }
                Spacer(minLength: 6)
                Text(dayLabel(proposal.day, today: today)).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .foregroundStyle(Color.accentColor)

            Text(prompt)
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)

            if proposal.pricedCount > 0 || proposal.entries.count > 1 {
                VStack(spacing: 10) {
                    ForEach(proposal.entries.indices, id: \.self) { index in
                        line(proposal.entries[index])
                    }
                    if let total = try? proposal.total() {
                        Divider()
                        HStack(alignment: .firstTextBaseline) {
                            Text(missing.isEmpty ? "Total" : "Subtotal")
                            Spacer(minLength: 8)
                            Text(verbatim: total)
                                .monospacedDigit().foregroundStyle(Color.primary)
                                .accessibilityIdentifier("draftTotal")
                        }
                        .font(.headline)
                    }
                }
            }
            controls
        }
        .padding(.top, 6)
    }

    private var prompt: String {
        if missing.count == 1 { return "What did you pay for \(missing[0].item)?" }
        if !missing.isEmpty { return "Can you fill in the missing prices?" }
        return proposal.entries.count == 1 ? "Does this look right?" : "Do these expenses look right?"
    }

    private func line(_ entry: ChatEntry) -> some View {
        LabeledContent {
            if let price = proposal.price(for: entry) {
                Text(verbatim: price).monospacedDigit().foregroundStyle(Color.primary)
            } else {
                Text("Price needed").font(.subheadline).foregroundStyle(.secondary)
            }
        } label: {
            Text(verbatim: entry.item)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var controls: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 24))
        if proposal.pricedCount == 0 {
            Button(proposal.entries.count == 1 ? "Enter price" : "Enter prices", action: edit)
                .buttonStyle(LedgerButtonStyle())
                .accessibilityIdentifier("editDraft")
            layout {
                Button("Add price later", action: confirm)
                    .frame(minHeight: 44).accessibilityIdentifier("confirmDraft")
                dismissButton
            }
            .frame(maxWidth: .infinity)
        } else {
            if !missing.isEmpty {
                Text("Only priced items count. You can add the rest later.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let problem = amountProblem {
                Text(problem).font(.subheadline).foregroundStyle(.red)
            } else {
                Button(actionTitle, action: confirm)
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityIdentifier("confirmDraft")
            }
            layout {
                Button(missing.isEmpty ? "Edit" : "Edit prices", action: edit)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("editDraft")
                dismissButton
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var actionTitle: String {
        if proposal.currency == nil { return "Choose currency" }
        return proposal.pricedCount == 1 ? "Save expense" : "Save \(proposal.pricedCount) expenses"
    }

    private var amountProblem: String? {
        do { _ = try proposal.total() }
        catch { return error.localizedDescription }
        return nil
    }

    private var dismissButton: some View {
        Button("Dismiss", role: .destructive, action: cancel)
            .frame(minHeight: 44)
            .accessibilityIdentifier("dismissMessage")
    }
}
