import SwiftUI

/// Each question has a permanent answer. The live ledger opens separately,
/// with the original scope as its starting point.
struct ChatAnswer: View {
    let ledger: LedgerSession
    let messageID: UUID
    let query: SpendingQuery
    let answerReady: () -> Void
    @State private var result: Result<SpendingReport?, Error>?
    @State private var inspecting: Purchase?
    @State private var exploring = false
    @State private var showAll = false

    var body: some View {
        if let filter = SpendingFilter(question: query), ledger.snapshot != nil {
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
                    currentLink
                } else {
                    ProgressView("Opening answer…")
                        .controlSize(.small)
                        .task(id: messageID) { await load() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(isPresented: $exploring) {
                SpendingSheet(ledger: ledger, filter: filter).modifier(PrivacyCover())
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
        let count = report.purchases.count
        let labels = filter.labels.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        let details = labels.isEmpty ? filter.periodLabel : "\(labels) · \(filter.periodLabel)"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "clock").accessibilityHidden(true)
                Text("When you asked")
            }
            .foregroundStyle(.secondary)
            .font(.caption.weight(.medium))
            .accessibilityAddTraits(.isHeader)
            if count == 0 {
                Text(report.isComplete ? "No recorded expenses for this period." : "No confirmed expenses yet.")
                    .accessibilityIdentifier("chatEmpty")
            } else {
                SpendingAmounts(report: report, identifier: "chatTotal")
            }
            Text(verbatim: details)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
                            SavedPurchases(ledger: ledger, report: report, scope: details)
                                .modifier(PrivacyCover())
                        }
                    }
                }
                .padding(.vertical, -5)
            }
        }
    }

    private func contribution(_ purchase: Purchase, showDay: Bool) -> some View {
        let title = Text(verbatim: purchase.item)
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

    private var currentLink: some View {
        Button { exploring = true } label: {
            HStack(spacing: 6) {
                Text("View current spending")
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .padding(.vertical, -9)
        .accessibilityHint("Open the latest amounts and filters for this question")
        .accessibilityIdentifier("chatFilters")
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
                    SpendingAmounts(report: report, identifier: "originalTotal")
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

private extension SpendingFilter {
    /// Chat questions supply all dates or a fixed half-open interval. Never
    /// turn an incomplete interval or an empty named selection into "all".
    init?(question: SpendingQuery) {
        guard let scope = try? question.validated() else { return nil }
        self.init()
        selection = scope.items
        if scope.from == nil && scope.until == nil { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let start = scope.from, let until = scope.until,
              let upper = PurchaseDay.date(until, zone: .gmt),
              let end = calendar.date(byAdding: .day, value: -1, to: upper) else { return nil }
        period = .range
        first = start
        last = PurchaseDay.key(end, zone: .gmt)
        guard (try? query()) == scope else { return nil }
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

    var body: some View {
        ForEach(report.totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
            if let value = report.totals[currency] {
                Text("\(currency.code) \(currency.formatted(value))")
                    .font(.title.weight(.semibold))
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
