import SwiftUI

/// Each question has a permanent answer. The live ledger opens separately,
/// with the original scope as its starting point.
struct ChatAnswer: View {
    let ledger: LedgerSession
    let messageID: UUID
    let query: SpendingQuery
    let answerReady: () -> Void
    @State private var result: Result<SpendingReport?, Error>?
    @State private var comparing: Purchase?
    @State private var priceHistory: Purchase?
    @State private var inspecting: Purchase?
    private struct LiveScope: Identifiable {
        let id = UUID()
        let filter: SpendingFilter
    }

    @State private var exploring: LiveScope?
    @State private var showAll = false

    var body: some View {
        if query.metric == .clarify, ledger.snapshot != nil {
            VStack(alignment: .leading, spacing: 5) {
                Text("Which expenses should I check?").font(.headline)
                Text("Try naming the item and time period, like “How much did I spend on coffee last week?”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("clarifySpending")
            .onAppear(perform: answerReady)
        } else if let filter = SpendingFilter(question: query), ledger.snapshot != nil {
            VStack(alignment: .leading, spacing: 10) {
                if let result {
                    Group {
                        switch result {
                        case .success(.some(let report)):
                            original(report, filter: filter)
                        case .success(.none):
                            Text("This older chat saved your question, but didn’t keep the original answer.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        case .failure(let error):
                            Text(error.localizedDescription).font(.subheadline)
                            if error as? SpendingError != .overflow {
                                Button { self.result = nil } label: {
                                    Text("Try again").frame(minHeight: 44).contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    .onAppear(perform: answerReady)
                    Divider()
                    currentLink(filter)
                } else {
                    ProgressView("Opening answer…")
                        .controlSize(.small)
                        .task(id: messageID) { await load() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(item: $comparing) { reference in
                ComparePrice(ledger: ledger, purchase: reference)
            }
            .sheet(item: $priceHistory) { reference in
                PriceHistory(ledger: ledger, purchase: reference)
            }
            .sheet(item: $exploring) { scope in
                SpendingSheet(ledger: ledger, filter: scope.filter).modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase, historical: true)
                    .modifier(PrivacyCover())
            }
        } else if ledger.snapshot != nil {
            Text("I couldn’t verify the items or dates in this question.")
        }
    }

    private func load() async {
        do {
            let report = try await ledger.answer(for: messageID)
            guard !Task.isCancelled else { return }
            result = .success(report)
        } catch {
            guard !Task.isCancelled else { return }
            result = .failure(error)
        }
    }

    private func original(_ report: SpendingReport, filter: SpendingFilter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "clock").accessibilityHidden(true)
                Text("When you asked")
            }
            .foregroundStyle(.secondary)
            .font(.caption.weight(.medium))
            .accessibilityAddTraits(.isHeader)
            if query.metric == .compare {
                if let other = report.comparison, let second = SpendingFilter(question: other.query) {
                    ComparisonSide(ledger: ledger, report: report, filter: filter, identifier: "comparisonFirst")
                    Divider()
                    ComparisonSide(ledger: ledger, report: other, filter: second, identifier: "comparisonSecond")
                    Difference(report: report, other: other, first: filter, second: second)
                } else {
                    Text("I couldn’t verify both sides of this comparison.")
                }
            } else {
                breakdown(report, filter: filter)
            }
        }
    }

    @ViewBuilder
    private func breakdown(_ report: SpendingReport, filter: SpendingFilter) -> some View {
        let count = report.purchases.count
        AnswerSummary(report: report, identifier: query.metric == .average ? "chatAverage" : "chatTotal")
        Text(verbatim: filter.comparisonLabel)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if query.metric == .latest || query.metric == .unitPrice, let purchase = report.purchases.first,
           let rate = purchase.unitPrice, let quantity = purchase.quantity {
            Text(verbatim: rate.label).font(.title.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier("answerUnitPrice")
            Text(verbatim: purchase.price + " for " + localizedQuantity(quantity))
                .font(.subheadline).foregroundStyle(.secondary)
            if query.metric == .unitPrice {
                if let prior = report.purchases.dropFirst().first, let old = prior.unitPrice,
                   let difference = rate.difference(from: old) {
                    let previous = dayLabel(prior.paidDay, today: "")
                    let change = difference == 0 ? "Same unit price" :
                        "\(rate.currency.code) \(rate.formatted(difference.magnitude)) \(difference > 0 ? "more" : "less") per \(rate.per)"
                    Text(verbatim: "\(change) compared with \(previous) (\(old.label)).")
                        .font(.subheadline)
                } else {
                    Text("Only one measured purchase in this unit and currency.").font(.footnote)
                }
            }
            if ledger.snapshot?.purchases.contains(purchase) == true {
                HStack(spacing: 12) {
                    Button("Compare a price") { comparing = purchase }
                        .buttonStyle(.bordered).accessibilityIdentifier("answerCompare")
                    Button("Price history") { priceHistory = purchase }
                        .frame(minHeight: 44)
                }.font(.subheadline.weight(.medium))
            } else {
                Text("This expense has since changed. Ask again to check the latest price.")
                    .foregroundStyle(.secondary).font(.footnote)
            }
        }
        if !report.isComplete {
            SpendingGaps(report: report, inChat: true)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if count > 0 {
            Divider()
            VStack(spacing: 0) {
                ForEach(report.purchases.prefix(3)) { purchase in
                    contribution(purchase, showDay: filter.period == .all || filter.first != filter.last)
                }
                if count > 3 {
                    Button { showAll = true } label: {
                        Text("Show all \(count) expenses")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("expandAnswer")
                    .sheet(isPresented: $showAll) {
                        SavedPurchases(ledger: ledger, report: report, scope: filter.comparisonLabel)
                            .modifier(PrivacyCover())
                    }
                }
            }
            .padding(.vertical, -5)
        }
    }

    private func contribution(_ purchase: Purchase, showDay: Bool) -> some View {
        let title = Text(verbatim: [purchase.item, purchase.quantity].compactMap { $0 }.joined(separator: " · "))
        let price = Text(verbatim: purchase.price).fontWeight(.medium).monospacedDigit()
        return Button {
            inspecting = purchase
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            title.fixedSize()
                            Spacer(minLength: 8)
                            price.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) { title; price }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if showDay {
                        Text(dayLabel(purchase.paidDay, today: ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.bold()).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("See the entry as it was when you asked")
        .accessibilityIdentifier("chatSource-\(purchase.item)")
    }

    private func currentLink(_ filter: SpendingFilter) -> some View {
        Group {
            if let other = query.against, let second = SpendingFilter(question: other.query) {
                Menu {
                    Button(filter.comparisonLabel) { exploring = LiveScope(filter: filter) }
                    Button(second.comparisonLabel) { exploring = LiveScope(filter: second) }
                } label: {
                    currentLabel("chevron.down")
                }
                .accessibilityHint("Choose which expenses to see in the current ledger")
            } else {
                Button { exploring = LiveScope(filter: filter) } label: {
                    currentLabel("arrow.up.right")
                }
                .accessibilityHint("Open the latest amounts and filters for this question")
            }
        }
        .padding(.vertical, -9)
        .accessibilityIdentifier("chatFilters")
    }

    private func currentLabel(_ symbol: String) -> some View {
        HStack(spacing: 6) {
            Text("View current spending").multilineTextAlignment(.leading)
            Image(systemName: symbol).font(.caption.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension SpendingFilter {
    var itemLabel: String {
        labels.isEmpty ? "All expenses" : labels.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    var comparisonLabel: String { "\(itemLabel) · \(periodLabel)" }
}

/// The saved rows are the evidence. Only a total or average should show
/// aggregate money. Tied extremes use the price of one matching purchase.
private struct AnswerSummary: View {
    let report: SpendingReport
    let identifier: String

    var body: some View {
        let count = report.purchases.count
        let metric = report.query.metric
        if metric == .count || metric == .list {
            Text(count == 1 ? "1 recorded expense" : "\(count) recorded expenses")
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier(metric == .count ? "chatCount" : "chatListCount")
        } else if metric == .exists {
            let matches = count == 1 ? "one recorded purchase" : "\(count) recorded purchases"
            Text(count == 0 ? "I found no confirmed matches." : "I found \(matches).")
                .font(.headline)
                .accessibilityIdentifier("chatExists")
        } else if metric == .unitPrice {
            Text(count == 0 ? "No measured purchase found. Include a quantity like 2 L when you log an item."
                 : "Latest measured price").font(.headline)
        } else if count == 0 {
            Text(report.isComplete ? "No recorded expenses for this period." : "No confirmed expenses yet.")
                .accessibilityIdentifier("chatEmpty")
        } else if metric == .first || metric == .latest {
            Text(metric == .first ? "First recorded purchase" : "Most recent purchase")
                .font(.headline)
                .accessibilityIdentifier("chatChronology")
        } else {
            if metric == .average {
                Text("Average per purchase").font(.subheadline.weight(.medium))
            } else if metric == .largest || metric == .smallest {
                Text(metric == .largest ? "Largest purchase" : "Smallest purchase")
                    .font(.subheadline.weight(.medium))
            }
            SpendingAmounts(report: report, identifier: identifier)
        }
    }
}

private struct ComparisonSide: View {
    let ledger: LedgerSession
    let report: SpendingReport
    let filter: SpendingFilter
    let identifier: String
    @State private var showingSources = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { showingSources = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: filter.comparisonLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if report.purchases.isEmpty {
                            Text("No confirmed expenses").font(.headline)
                        } else {
                            SpendingAmounts(report: report, identifier: identifier, font: .title3.weight(.semibold))
                        }
                    }
                    Spacer(minLength: 0)
                    if !report.purchases.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold()).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(report.purchases.isEmpty)
            .accessibilityHint(report.purchases.isEmpty ? "" : "Inspect the purchases in this saved total")
            .accessibilityIdentifier(identifier)
            .sheet(isPresented: $showingSources) {
                SavedPurchases(ledger: ledger, report: report, scope: filter.comparisonLabel)
                    .modifier(PrivacyCover())
            }
            SpendingGaps(report: report, inChat: true)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct Difference: View {
    let report: SpendingReport
    let other: SpendingReport
    let first: SpendingFilter
    let second: SpendingFilter

    // Name the subject explicitly. A signed number alone has no direction.
    private var subject: String {
        if first.selection == second.selection { return first.periodLabel }
        if first.periodLabel == second.periodLabel { return first.itemLabel }
        return first.comparisonLabel
    }

    var body: some View {
        let changes = report.differences
        if !report.isComplete || !other.isComplete {
            Text("The records were incomplete, so I couldn’t compare the totals.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if changes.isEmpty {
            Text("I need a recorded amount in the same currency on each side to compare.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            ForEach(changes.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
                if let value = changes[currency] {
                    let amount = "\(currency.code) \(currency.formatted(abs(value)))"
                    let difference = value > 0 ? "more" : "less"
                    let label = value == 0 ? "Equal spending in \(currency.code)" : "\(amount) \(difference) for \(subject)"
                    Text(verbatim: label)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chatDifference-\(currency.code)")
                }
            }
        }
    }
}

/// A lazy list keeps long histories out of the chat scroll view. This sheet
/// receives the saved report and has no path to the current spending query.
private struct SavedPurchases: View {
    let ledger: LedgerSession
    let report: SpendingReport
    let scope: String
    @State private var inspecting: Purchase?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    AnswerSummary(report: report, identifier: "originalTotal")
                    Text(verbatim: scope).foregroundStyle(.secondary)
                    SpendingGaps(report: report, inChat: true)
                }
                Section("Included expenses · \(report.purchases.count)") {
                    ForEach(report.purchases) { purchase in
                        SpendingSourceLink(purchase: purchase, identifier: "originalSource") {
                            inspecting = purchase
                        }
                    }
                }
            }
            .navigationTitle("When you asked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase, historical: true)
                    .modifier(PrivacyCover())
            }
        }
    }
}

/// Used only for live ledger views. A new request invalidates amounts and sources together.
struct LiveSpending<Content: View>: View {
    let ledger: LedgerSession
    let filter: SpendingFilter
    let content: (SpendingReport) -> Content
    @State private var loaded: (key: Request, result: Result<SpendingReport, Error>)?

    init(ledger: LedgerSession, filter: SpendingFilter,
         @ViewBuilder content: @escaping (SpendingReport) -> Content) {
        self.ledger = ledger
        self.filter = filter
        self.content = content
    }

    private struct Request: Equatable {
        let filter: SpendingFilter
        let version: Int
    }

    var body: some View {
        let request = Request(filter: filter, version: ledger.version)
        if ledger.snapshot != nil {
            if let answer = loaded, answer.key == request {
                switch answer.result {
                case .success(let report):
                    content(report)
                case .failure(let error):
                    VStack(alignment: .leading) {
                        Text(error.localizedDescription)
                        Button("Try again") { loaded = nil }.frame(minHeight: 44)
                    }
                    .padding()
                }
            } else {
                ProgressView("Checking expenses…")
                    .padding()
                    .task(id: request) {
                        let result: Result<SpendingReport, Error>
                        do {
                            result = .success(try await ledger.spending(request.filter.query()))
                        } catch {
                            result = .failure(error)
                        }
                        guard !Task.isCancelled, ledger.version == request.version else { return }
                        loaded = (request, result)
                    }
            }
        }
    }
}

struct SpendingBalance: View {
    let report: SpendingReport
    let identifier: String

    var body: some View {
        if report.purchases.isEmpty {
            Text(report.isComplete ? "No recorded purchases" : "No confirmed matches")
                .font(.title3.bold())
        } else {
            SpendingAmounts(report: report, identifier: identifier)
            Text(report.isComplete ? "Confirmed spending" : "Confirmed spending so far")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct SpendingAmounts: View {
    let report: SpendingReport
    let identifier: String
    var font: Font = .title.weight(.semibold)

    var body: some View {
        let amounts = report.amounts
        ForEach(amounts.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
            if let value = amounts[currency] {
                Text("\(currency.code) \(currency.formatted(value))")
                    .font(font)
                    .monospacedDigit().minimumScaleFactor(0.6)
                    .accessibilityIdentifier("\(identifier)-\(currency.code)")
            }
        }
    }
}

struct SpendingGaps: View {
    let report: SpendingReport
    let inChat: Bool

    var body: some View {
        if !report.missing.isEmpty {
            Label("No matching purchase for \(report.missing.joined(separator: ", ")).",
                  systemImage: "magnifyingglass")
                .accessibilityIdentifier(inChat ? "chatMissing" : "missingItems")
        }
        ForEach(report.pending) { draft in
            Label(inChat ? "\(draft.item) was pending." : "\(draft.item) is pending. Finish saving it in your ledger.",
                  systemImage: "clock")
                .accessibilityIdentifier(inChat ? "chatPending" : "pendingExpense")
        }
        ForEach(report.priceCards.indices, id: \.self) { index in
            Label(inChat ? "\(report.priceCards[index]) had no price yet." : "\(report.priceCards[index]) still needs a price.",
                  systemImage: "clock")
                .accessibilityIdentifier(inChat ? "chatPending" : "pendingExpense")
        }
        if report.unfinishedCount > 0 {
            Label(inChat ? "Some entries were unfinished." : "Some entries are unfinished. These totals may change.",
                  systemImage: "clock")
                .accessibilityIdentifier(inChat ? "chatUnfinished" : "unfinishedExpenses")
        }
    }
}

struct SpendingSourceLink: View {
    let purchase: Purchase
    let identifier: String
    var history: [Purchase] = []
    let inspect: () -> Void

    var body: some View {
        Button(action: inspect) {
            HStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        details.fixedSize()
                        Spacer()
                        price.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) { details; price }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("View the saved entry and its history")
        .accessibilityIdentifier("\(identifier)-\(purchase.item)")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: purchase.item).font(.body.weight(.medium))
            Text(dayLabel(purchase.paidDay, today: "")).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var price: some View {
        ExpensePrices(current: purchase, history: history)
    }
}
