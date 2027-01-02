import SwiftUI

/// A saved answer cites the revision it originally counted. Only live sources can edit.
struct SourceSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase
    var historical = false
    @State private var editing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EntryHistory(ledger: ledger, purchase: purchase, historical: historical) { editing = true }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("closeSource")
                    }
                }
                .sheet(isPresented: $editing, onDismiss: {
                    if ledger.snapshot?.purchases.contains(purchase) != true { dismiss() }
                }) {
                    DaybookExpenseSheet(ledger: ledger, purchase: purchase)
                }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
    }
}

/// Share the recorded revisions between answer citations and the inline editor.
struct EntryHistory: View {
    let ledger: LedgerSession
    let purchase: Purchase
    var historical = false
    var edit: (() -> Void)?
    @State private var history: EntryHistoryPresentation?
    @State private var failure: String?

    var body: some View {
        Group {
            if edit == nil {
                VStack(alignment: .leading, spacing: 14) {
                    revisions
                    if let series = PriceHistory.series(for: purchase, in: ledger.snapshot),
                       series.records.count > 1 {
                        PriceRecords(series: series)
                    } else if purchase.quantity == nil {
                        let receipts = LedgerPriceSeries.latestUnmeasuredByShop(for: purchase, in: ledger.snapshot)
                        if receipts.count > 1 {
                            Text("Last paid by shop or brand").ledgerSectionLabel()
                            ForEach(receipts) { receipt in
                                LabeledContent {
                                    Text(verbatim: receipt.price).monospacedDigit()
                                } label: {
                                    Text(verbatim: receipt.shop ?? "")
                                    Text(dayLabel(receipt.paidDay, today: ""))
                                }
                            }
                            Text("These are purchase totals. Add quantities to compare unit prices.")
                                .font(.footnote).foregroundStyle(Color.journalBody)
                        }
                    }
                }
            } else {
                List { revisions }
                    .ledgerList(historical ? "At the time" : "Expense history")
            }
        }
        .task(id: ledger.version) {
            guard ledger.snapshot != nil else { return }
            do {
                let sources = try await ledger.source(for: purchase)
                guard !Task.isCancelled else { return }
                history = EntryHistoryPresentation(sources)
                failure = nil
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private var revisions: some View {
        if ledger.snapshot == nil {
            Text("Unlock your iPhone to see this entry.")
                .ledgerRows()
        } else if let failure {
            Text(failure).ledgerRows()
        } else if let history {
            // Inline editing already shows the item, total, quantity, rate and day.
            if let edit {
                summary
                if !historical {
                    Button("Edit expense", action: edit)
                        .buttonStyle(LedgerButtonStyle())
                        .accessibilityIdentifier("editSource")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                ForEach(history.edits) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(change.fields, id: \.self) { field in
                            difference(field, from: change.previous, to: change.source.purchase)
                        }
                        timestamp(change.source)
                    }
                    .accessibilityElement(children: .contain)
                }
                provenance(history)
            }
            .ledgerRows()
        } else {
            ProgressView("Checking entry…").ledgerRows()
        }
    }

    private var summary: some View {
        Section {
            LabeledContent("Item", value: purchase.item)
            if let shop = purchase.shop { LabeledContent("Shop/Brand", value: shop) }
            if let variety = purchase.variety { LabeledContent("Variety", value: variety) }
            LabeledContent("Category", value: purchase.category.title)
            if let quantity = purchase.quantity {
                LabeledContent("Quantity", value: localizedQuantity(quantity))
            }
            if let rate = purchase.unitPriceLabel {
                LabeledContent("Unit price", value: rate).monospacedDigit()
            }
            LabeledContent("Paid") {
                Text(verbatim: purchase.price)
                    .font(.journal(.title3))
                    .foregroundStyle(Color.daybookInk)
            }
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Paid \(purchase.price)")
            LabeledContent("Purchase date", value: dayLabel(purchase.paidDay, today: ""))
        } header: {
            Text(historical ? "Included in this answer" : "Included in spending")
                .ledgerSectionLabel(.accentColor)
        }
        .ledgerRows()
    }

    @ViewBuilder private func difference(_ field: EntryHistoryPresentation.Field,
                                         from old: Purchase, to new: Purchase) -> some View {
        switch field {
        case .item:
            Text("Item · \(old.item) → \(new.item)")
        case .amount:
            ViewThatFits(in: .horizontal) {
                HStack { priceChange(from: old, to: new) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) { priceChange(from: old, to: new) }
            }
            .monospacedDigit()
        case .quantity:
            labelChange("Quantity", from: old.quantity.map { localizedQuantity($0) },
                        to: new.quantity.map { localizedQuantity($0) })
        case .shop:
            labelChange("Shop/Brand", from: old.shop, to: new.shop)
        case .variety:
            labelChange("Variety", from: old.variety, to: new.variety)
        case .day:
            Text("Purchase date · \(dayLabel(old.paidDay, today: "")) → \(dayLabel(new.paidDay, today: ""))")
        case .category:
            Text("Category · \(old.category.title) → \(new.category.title)")
        }
    }

    @ViewBuilder private func labelChange(_ name: String, from old: String?, to new: String?) -> some View {
        if let old, let new {
            Text(verbatim: "\(name) · \(old) → \(new)")
        } else if let new {
            Text(verbatim: "Added \(name.lowercased()) · \(new)")
        } else if let old {
            Text(verbatim: "Removed \(name.lowercased()) · \(old)")
        }
    }

    @ViewBuilder private func priceChange(from old: Purchase, to new: Purchase) -> some View {
        Text("Paid").accessibilityHidden(true)
        PreviousPrice(value: old.price)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Paid \(old.price)")
        Text("→ \(new.price)").accessibilityLabel("Changed to \(new.price)")
    }

    private func provenance(_ history: EntryHistoryPresentation) -> some View {
        let original = history.original
        return DisclosureGroup {
            if let message = original.originalText {
                evidence(message, identifier: "sourceMessage")
            } else if original.replyText == nil {
                LabeledContent("Amount entered", value: original.draft.amount)
                    .monospacedDigit()
                    .accessibilityIdentifier("entered-\(original.id)")
            }
            if let reply = original.replyText {
                evidence(reply, title: "Price reply", identifier: "sourceReply")
            }
            if let earlier = original.priorDraft {
                LabeledContent("Before price correction") { PreviousPrice(value: earlier.amount) }
            }
            ForEach(history.unchanged) { source in
                LabeledContent("Saved without changes", value: recordedTime(source))
                    .font(.footnote)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Original entry")
                timestamp(original)
            }
        }
    }

    private func timestamp(_ source: PurchaseSource) -> some View {
        Text(verbatim: recordedTime(source)).font(.footnote).foregroundStyle(Color.journalBody)
    }

    private func evidence(_ text: String, title: String? = nil, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).ledgerSectionLabel() }
            Text(verbatim: text).font(.journalItalic(.title3)).accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 4)
    }

    private func recordedTime(_ entry: PurchaseSource) -> String {
        let date = Date(timeIntervalSince1970: Double(entry.receivedMS) / 1000)
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened).timeZone(.specificName(.short))
        style.timeZone = TimeZone(identifier: entry.timeZone) ?? .gmt
        return date.formatted(style)
    }
}
