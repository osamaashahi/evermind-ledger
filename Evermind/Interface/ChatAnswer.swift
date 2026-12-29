import SwiftUI

/// The saved question owns its original scope. Exploring a different scope
/// changes this card temporarily and never rewrites what the person asked.
struct ChatAnswer: View {
    let ledger: LedgerSession
    let query: SpendingQuery
    @State private var adjustment: SpendingFilter?
    @State private var inspecting: Purchase?
    @State private var editing = false

    var body: some View {
        if let original = SpendingFilter(question: query), ledger.snapshot != nil {
            let filter = adjustment ?? original
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    editing = true
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Current · \(filter.periodLabel)")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Color.mist)
                            Text(filter.selection == .all ? "All items" : filter.labels.joined(separator: ", "))
                                .font(.headline)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10)
                    .background(Color.pine)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Adjust items or dates and see all expenses")
                .accessibilityIdentifier("chatFilters")

                LiveSpending(ledger: ledger, filter: filter) { report in
                    VStack(alignment: .leading, spacing: 4) {
                        SpendingBalance(report: report, identifier: "chatTotal")
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.pine)
                    if !report.isComplete {
                        VStack(alignment: .leading, spacing: 8) {
                            SpendingGaps(report: report, inChat: true)
                        }
                        .font(.subheadline)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.nectar.opacity(0.16))
                    }
                    ForEach(report.purchases.prefix(3)) { purchase in
                        Divider()
                        SpendingSourceLink(purchase: purchase, identifier: "chatSource") {
                            inspecting = purchase
                        }
                        .padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    if report.purchases.count > 3 {
                        Button("View all \(report.purchases.count) expenses") { editing = true }
                            .frame(minHeight: 44).padding(.horizontal, 16)
                    }
                }

                if adjustment != nil {
                    Divider()
                    Button("Reset to question") { adjustment = nil }
                        .frame(minHeight: 44).padding(.horizontal, 16)
                }
            }
            .background(Color.paper)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
            ForEach(report.totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
                if let value = report.totals[currency] {
                    Text("\(currency.code) \(currency.formatted(value))")
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit().minimumScaleFactor(0.6)
                        .accessibilityIdentifier("\(identifier)-\(currency.code)")
                }
            }
            Text(report.isComplete ? "Confirmed spending" : "Confirmed spending so far")
                .font(.subheadline).foregroundStyle(Color.mist)
        }
    }
}

struct SpendingGaps: View {
    let report: SpendingReport
    let inChat: Bool

    var body: some View {
        if !report.missing.isEmpty {
            Label("No matching expense for \(report.missing.joined(separator: ", ")) in these dates.",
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
            Text(purchase.item).font(.headline)
            Text(dayLabel(purchase.paidDay, today: "")).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var price: some View {
        Text(purchase.price).fontWeight(.medium).monospacedDigit()
    }
}
