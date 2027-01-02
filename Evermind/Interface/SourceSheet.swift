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

/// Share the recorded revisions between answer citations and the entry timeline.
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
                VStack(spacing: 0) {
                    DaybookSheetTitle(title: "Entry history", closeLabel: "Close entry history")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if ledger.snapshot == nil {
                                Text("Unlock your iPhone to see this entry.")
                            } else if let failure {
                                Text(failure)
                            } else if let history {
                                timeline(history)
                            } else {
                                ProgressView("Checking entry…")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 22)
                    }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, 21).padding(.top, 18)
                .foregroundStyle(Color.daybookInk)
                .presentationBackground(Color.conversation)
                .presentationCornerRadius(25)
                .presentationDragIndicator(.visible)
                .presentationDetents([.medium, .large])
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

    @ViewBuilder private func timeline(_ history: EntryHistoryPresentation) -> some View {
        HStack(spacing: 10) {
            JournalEtching(category: purchase.category, item: purchase.item)
            Text(verbatim: purchase.itemWithVariety).font(.journal(.body))
            JournalLeader()
            Text(verbatim: purchase.price).font(.journal(.headline)).monospacedDigit()
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Color.journalRule.frame(height: 0.5) }
        .padding(.bottom, 20)
        ForEach(history.edits) { change in
            event(change.additionsOnly ? "Details added" : "Updated", source: change.source) {
                ForEach(change.fields, id: \.self) { field in
                    difference(field, from: change.previous, to: change.source.purchase)
                }
            }
        }
        event("Original entry", source: history.original, original: true) {
            originalDetails(history)
        }
    }

    private func event<Content: View>(_ title: String, source: PurchaseSource, original: Bool = false,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.journal(.headline)).accessibilityAddTraits(.isHeader)
            content().font(.subheadline).foregroundStyle(Color.journalBody)
            timestamp(source)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 25).padding(.bottom, 24)
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .top) {
                if !original { Color.journalRule.frame(width: 1).padding(.top, 12).padding(.bottom, -12) }
                Circle().fill(original ? Color.conversation : Color.accentColor)
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 1.5))
                    .frame(width: 10, height: 10).padding(.top, 7)
            }.accessibilityHidden(true)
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
        DisclosureGroup {
            originalDetails(history)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Original entry")
                timestamp(history.original)
            }
        }
    }

    @ViewBuilder private func originalDetails(_ history: EntryHistoryPresentation) -> some View {
        let original = history.original
        if let message = original.originalText {
            evidence(message, identifier: "sourceMessage")
        } else if original.replyText == nil {
            if edit == nil { Text(verbatim: original.purchase.itemWithVariety).font(.journalItalic(.body)) }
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
