import SwiftUI

/// The saved question owns its original scope. Exploring a different scope
/// changes this card temporarily and never rewrites what the person asked.
struct ChatAnswer: View {
    let ledger: LedgerSession
    let query: SpendingQuery
    let answerReady: () -> Void
    @State private var adjustment: SpendingFilter?
    @State private var inspecting: Purchase?
    @State private var editing = false

    private func emptyReply(_ report: SpendingReport) -> String {
        guard report.isComplete else { return "No confirmed purchases yet." }
        if report.query.from == nil { return "You haven’t recorded any purchases yet." }
        return "I couldn’t find any purchases for this period."
    }

    private func items(_ filter: SpendingFilter) -> String {
        if filter.selection == .all { return "All expenses" }
        return filter.labels.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    private func summary(_ report: SpendingReport) -> String {
        let count = report.purchases.count
        let included = count == 1 ? "1 confirmed expense" : "\(count) confirmed expenses"
        return report.isComplete ? included : "\(included) so far"
    }

    var body: some View {
        if let original = SpendingFilter(question: query), let snapshot = ledger.snapshot {
            let filter = adjustment ?? original
            VStack(alignment: .leading, spacing: 0) {
                filters(filter)
                LiveSpending(ledger: ledger, filter: filter) { report in
                    totals(report)
                        .padding(.bottom, 14)
                        .onAppear(perform: answerReady)
                    if !report.isComplete {
                        VStack(alignment: .leading, spacing: 8) {
                            SpendingGaps(report: report, inChat: true)
                        }
                        .font(.subheadline)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.paper, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.bottom, 8)
                    }
                    ForEach(report.purchases.prefix(3)) { purchase in
                        let history = snapshot.editHistory[purchase.id] ?? []
                        Divider()
                        VStack(alignment: .leading, spacing: 3) {
                            SpendingSourceLink(purchase: purchase, identifier: "chatSource", history: history) {
                                inspecting = purchase
                            }
                            ExpenseChanges(current: purchase, history: history,
                                           identifier: "answerPrevious-\(purchase.item)")
                        }
                        .padding(.vertical, 8)
                    }
                    if report.purchases.count > 3 {
                        Button("View all \(report.purchases.count) expenses") { editing = true }
                            .frame(minHeight: 44)
                    }
                }

                if adjustment != nil {
                    Divider()
                    Button("Reset to question") { adjustment = nil }
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14))
                    .allowsHitTesting(false)
            }
            .onChange(of: query) { _, _ in adjustment = nil }
            .sheet(isPresented: $editing) {
                SpendingSheet(ledger: ledger, filter: filter) { next in
                    adjustment = (try? next.query()) == query ? nil : next
                }
                .modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase).modifier(PrivacyCover())
            }
        } else if ledger.snapshot != nil {
            Text("The items or dates could not be verified. Ask again to check spending.")
        }
    }

    private func filters(_ filter: SpendingFilter) -> some View {
        Button { editing = true } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current · \(filter.periodLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(items(filter)).font(.body.weight(.medium))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Adjust items or dates across the whole ledger")
        .accessibilityIdentifier("chatFilters")
    }

    private func totals(_ report: SpendingReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if report.purchases.isEmpty {
                Text(emptyReply(report))
                    .font(.body)
                    .accessibilityIdentifier("chatEmpty")
            } else {
                SpendingAmounts(report: report, identifier: "chatTotal")
                Text(summary(report)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// Both presentations invalidate the whole answer when its filter or the
/// committed snapshot changes. Stale totals cannot outlive their citations.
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
            Label("\(draft.item) is pending. Finish saving it in your ledger.", systemImage: "clock")
                .accessibilityIdentifier(inChat ? "chatPending" : "pendingExpense")
        }
        ForEach(report.priceCards.indices, id: \.self) { index in
            Label("\(report.priceCards[index]) still needs a price.", systemImage: "clock")
                .accessibilityIdentifier(inChat ? "chatPending" : "pendingExpense")
        }
        if report.unfinishedCount > 0 {
            Label("Some entries are unfinished. These totals may change.", systemImage: "clock")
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
