import SwiftUI

/// A saved answer cites the revision it originally counted. Only live sources can edit.
struct SourceSheet: View {
    let ledger: LedgerSession
    let purchase: Purchase
    var historical = false
    @State private var history: [PurchaseSource] = []
    @State private var failure: String?
    @State private var editing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if ledger.snapshot == nil {
                    Text("Unlock your iPhone to see this entry.")
                        .ledgerRows()
                } else if let failure {
                    Text(failure).ledgerRows()
                } else if history.isEmpty {
                    ProgressView("Checking entry…").ledgerRows()
                } else {
                    if let first = history.first, let message = first.originalText {
                        Section {
                            evidence("Original message", message, identifier: "sourceMessage")
                            if let reply = first.replyText {
                                evidence("Price reply", reply, identifier: "sourceReply")
                            }
                        }
                        .ledgerRows()
                    }
                    ForEach(history) { source in
                        Section {
                            LabeledContent("Item", value: source.draft.item)
                            if let quantity = source.purchase.quantity {
                                LabeledContent("Quantity", value: localizedQuantity(quantity))
                            }
                            if let rate = source.purchase.unitPriceLabel {
                                LabeledContent("Unit price", value: rate)
                                    .monospacedDigit()
                            }
                            LabeledContent("Paid") {
                                if source.purchase.amountMinor != purchase.amountMinor {
                                    PreviousPrice(value: source.purchase.price)
                                } else {
                                    Text(verbatim: source.purchase.price)
                                        .font(.journal(.title3))
                                        .foregroundStyle(Color.daybookInk)
                                }
                            }
                            .monospacedDigit()
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Paid \(source.purchase.price)")
                            LabeledContent("Purchase date", value: dayLabel(source.draft.paidDay, today: ""))
                            LabeledContent("Amount entered", value: source.draft.amount)
                                .monospacedDigit()
                                .accessibilityIdentifier("entered-\(source.id)")
                            if let earlier = source.priorDraft {
                                LabeledContent("Before price correction") {
                                    PreviousPrice(value: earlier.amount)
                                }
                            }
                            LabeledContent("Recorded", value: recordedTime(source))
                                .font(.footnote)
                        } header: {
                            if source.purchase == purchase {
                                Text(historical ? "Included in this answer" : "Included in spending")
                                    .ledgerSectionLabel(.accentColor)
                            } else if source.id == history.last?.id {
                                Text("Original entry").ledgerSectionLabel()
                            } else {
                                Text("Earlier entry").ledgerSectionLabel()
                            }
                        }
                        .ledgerRows()
                    }
                    if !historical {
                        Button("Edit expense") { editing = true }
                            .buttonStyle(LedgerButtonStyle())
                            .accessibilityIdentifier("editSource")
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .ledgerList(historical ? "At the time" : "Expense history")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("closeSource")
                }
            }
            .task(id: ledger.version) {
                guard ledger.snapshot != nil else { return }
                do {
                    history = try await ledger.source(for: purchase)
                    failure = nil
                } catch {
                    if !Task.isCancelled { failure = error.localizedDescription }
                }
            }
            .sheet(isPresented: $editing, onDismiss: {
                if ledger.snapshot?.purchases.contains(purchase) != true { dismiss() }
            }) {
                DaybookExpenseSheet(ledger: ledger, purchase: purchase).modifier(PrivacyCover())
            }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
    }

    private func evidence(_ title: String, _ text: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).ledgerSectionLabel()
            Text(verbatim: text).font(.journalItalic(.title3)).accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 4)
    }

    private func recordedTime(_ entry: PurchaseSource) -> String {
        let date = Date(timeIntervalSince1970: Double(entry.receivedMS) / 1000)
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "en"))
        style.timeZone = TimeZone(identifier: entry.timeZone) ?? .gmt
        return "\(date.formatted(style)) · \(style.timeZone.identifier)"
    }
}
