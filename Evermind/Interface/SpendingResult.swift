import SwiftUI

/// One read-only calculation. Dismissing the result leaves no question history.
struct SpendingResult: View {
    let ledger: LedgerSession
    let query: SpendingQuery
    let question: String
    let editQuestion: () -> Void
    @State private var result: Result<SpendingReport, Error>?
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
            VStack(alignment: .leading, spacing: 8) {
                questionTitle
                Text("Which expenses should I check?").font(.journal(.title3))
                    .accessibilityIdentifier("clarifySpending")
                Text("Try naming the item and time period, like “How much did I spend on coffee last week?”")
                    .font(.subheadline)
                    .foregroundStyle(Color.journalBody)
                    .fixedSize(horizontal: false, vertical: true)
                editButton
            }
            .answerPaper()

        } else if let filter = SpendingFilter(question: query), ledger.snapshot != nil {
            VStack(alignment: .leading, spacing: 16) {
                if let result {
                    VStack(alignment: .leading, spacing: 10) {
                        Group {
                            switch result {
                            case .success(let report):
                                original(report, filter: filter)
                            case .failure(let error):
                                questionTitle
                                Text(error.localizedDescription).font(.subheadline)
                                if error as? SpendingError != .overflow {
                                    Button { self.result = nil } label: {
                                        Text("Try again").frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                }
                            }
                        }

                        currentLink(filter)
                    }
                    .answerPaper()
                    if case .success(let report) = result, query.metric != .compare,
                       !report.purchases.isEmpty {
                        sources(report, filter: filter)
                    }
                } else {
                    ProgressView("Opening answer…")
                        .controlSize(.small)
                        .task(id: ledger.version) { await load() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: ledger.version) { result = nil }
            .sheet(item: $comparing) { reference in
                ComparePrice(ledger: ledger, purchase: reference).presentationBackground(Color.conversation)
            }
            .sheet(item: $priceHistory) { reference in
                PriceHistory(ledger: ledger, purchase: reference).presentationBackground(Color.conversation)
            }
            .sheet(item: $exploring) { scope in
                SpendingSheet(ledger: ledger, filter: scope.filter).modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase)
                    .modifier(PrivacyCover())
            }
        } else if ledger.snapshot != nil {
            VStack(alignment: .leading, spacing: 8) {
                questionTitle
                Text("I couldn’t verify the items or dates in this question.")
                editButton
            }.answerPaper()
        }
    }

    private var editButton: some View {
        Button("Edit question", action: editQuestion)
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 44)
            .accessibilityIdentifier("editQuestion")
    }

    @ViewBuilder private var questionTitle: some View {
        Group {
            Text(verbatim: question)
                .font(.journal(.title2)).foregroundStyle(Color.daybookInk)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func load() async {
        do {
            let report = try await ledger.spending(query)
            guard !Task.isCancelled else { return }
            result = .success(report)
        } catch {
            guard !Task.isCancelled else { return }
            result = .failure(error)
        }
    }

    private func original(_ report: SpendingReport, filter: SpendingFilter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let scope = query.metric == .compare ? "" : " · " + filter.comparisonLabel
            Text(verbatim: "Spending" + scope)
                .font(.journalMeta(.caption)).tracking(0.7).textCase(.uppercase)
                .foregroundStyle(Color.accentColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            questionTitle
            if query.metric == .compare {
                if let other = report.comparison, let second = SpendingFilter(question: other.query) {
                    ComparisonSide(ledger: ledger, report: report, filter: filter, identifier: "comparisonFirst")
                    Rectangle().fill(Color.journalRule).frame(height: 1)
                    ComparisonSide(ledger: ledger, report: other, filter: second, identifier: "comparisonSecond")
                    Difference(report: report, other: other, first: filter, second: second)
                } else {
                    Text("I couldn’t verify both sides of this comparison.")
                }
            } else {
                breakdown(report)
            }
        }
    }

    @ViewBuilder
    private func breakdown(_ report: SpendingReport) -> some View {
        if query.metric == .latest || query.metric == .unitPrice, let purchase = report.purchases.first,
           let rate = purchase.unitPrice, let quantity = purchase.quantity {
            let details = [purchase.variety, purchase.shop].compactMap { $0 }.joined(separator: " · ")
            if !details.isEmpty {
                Text(verbatim: details).font(.subheadline.weight(.medium)).foregroundStyle(Color.journalBody)
            }
            if query.metric == .latest {
                Text(verbatim: purchase.price)
                    .font(.journal(.largeTitle)).monospacedDigit()
                    .accessibilityIdentifier("answerPaid")
                Text(verbatim: localizedQuantity(quantity) + " · " + dayLabel(purchase.paidDay, today: ""))
                    .font(.subheadline).foregroundStyle(Color.journalBody)
            }
            let value = Text(verbatim: rate.formatted(rate.minorPerUnit, compact: true))
                .font(query.metric == .latest ? .subheadline : .journal(.largeTitle))
            let unit = Text(verbatim: "\(rate.currency.code) / \(rate.per)").font(.journalMeta(.subheadline))
                .foregroundStyle(Color.journalBody)
            Text("\(value) \(unit)").monospacedDigit()
                .accessibilityLabel(Text(verbatim: rate.label))
                .accessibilityIdentifier("answerUnitPrice")
            if query.metric == .unitPrice {
                Text(verbatim: purchase.price + " for " + localizedQuantity(quantity) + " · " + dayLabel(purchase.paidDay, today: ""))
                    .font(.subheadline).foregroundStyle(Color.journalBody)
                if let prior = report.purchases.dropFirst().first, prior.priceSeriesKey == purchase.priceSeriesKey,
                   let old = prior.unitPrice,
                   let difference = rate.difference(from: old) {
                    let previous = [prior.shop, dayLabel(prior.paidDay, today: "")].compactMap { $0 }.joined(separator: " · ")
                    let change = difference == 0 ? "Same unit price" :
                        "\(rate.currency.code) \(rate.formatted(difference.magnitude)) \(difference > 0 ? "more" : "less") per \(rate.per)"
                    Text(verbatim: "\(change) compared with \(previous) (\(old.label)).")
                        .font(.subheadline).foregroundStyle(Color.journalBody)
                } else {
                    Text("Only one comparable purchase recorded.")
                        .font(.footnote).foregroundStyle(Color.journalMuted)
                }
            }
            if ledger.snapshot?.purchases.contains(purchase) == true {
                comparisonActions(purchase)
            } else {
                Text("This expense has since changed. Ask again to check the latest price.")
                    .foregroundStyle(Color.journalBody).font(.footnote)
            }
        } else {
            AnswerSummary(report: report, identifier: query.metric == .average ? "chatAverage" : "chatTotal")
        }
        if !report.isComplete {
            SpendingGaps(report: report)
                .labelStyle(.titleOnly)
                .font(.footnote).foregroundStyle(Color.journalPending)
        }
    }

    private func comparisonActions(_ purchase: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle().fill(Color.journalRule).frame(height: 1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { priceButtons(purchase) }.fixedSize()
                VStack(alignment: .leading, spacing: 2) { priceButtons(purchase) }
            }
            .buttonStyle(.plain)
            .font(.footnote.weight(.medium))
        }
    }

    @ViewBuilder private func priceButtons(_ purchase: Purchase) -> some View {
        Button { comparing = purchase } label: {
            Text("Compare a price")
                .foregroundStyle(Color.daybookInk)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(Color.journalPale, in: RoundedRectangle(cornerRadius: 8))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("answerCompare")
        Button { priceHistory = purchase } label: {
            HStack(spacing: 5) {
                Text("Price history")
                Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
            }
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
    }

    private func sources(_ report: SpendingReport, filter: SpendingFilter) -> some View {
        let count = report.purchases.count
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            if query.metric == .latest || query.metric == .unitPrice, report.purchases.first?.unitPrice != nil {
                AnswerSummary(report: report, identifier: "chatTotal")
                    .padding(.vertical, 10)
                Rectangle().fill(Color.journalRuleSoft).frame(height: 1)
            }
            ForEach(report.purchases.prefix(3)) { purchase in
                if purchase.id != report.purchases.first?.id {
                    Rectangle().fill(Color.journalRuleSoft).frame(height: 1)
                }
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
        .padding(.horizontal, 15)
        .background(Color.paper, in: shape)
        .overlay { shape.strokeBorder(Color.journalRule).allowsHitTesting(false) }
    }

    private func contribution(_ purchase: Purchase, showDay: Bool) -> some View {
        let title = Text(verbatim: purchase.itemWithVariety).font(.callout)
        let metadata = [purchase.shop ?? "", localizedQuantity(purchase.quantity), showDay ? dayLabel(purchase.paidDay, today: "") : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let price = Text(verbatim: purchase.price).font(.journal(.title3)).monospacedDigit()
        return Button {
            inspecting = purchase
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        title.fixedSize()
                        JournalLeader()
                        price.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) { title; price }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !metadata.isEmpty {
                    Text(verbatim: metadata).font(.caption).foregroundStyle(Color.journalMuted)
                }
            }
            .foregroundStyle(Color.daybookInk)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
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
                    currentLabel("arrow.right")
                }
                .accessibilityHint("Open the latest amounts and filters for this question")
            }
        }
        .padding(.bottom, -6)
        .accessibilityIdentifier("chatFilters")
    }

    private func currentLabel(_ symbol: String) -> some View {
        HStack(spacing: 6) {
            Text("Filter spending").multilineTextAlignment(.leading)
            Image(systemName: symbol).font(.caption.weight(.semibold))
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Color.journalBody)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private extension View {
    func answerPaper() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return self
            .foregroundStyle(Color.daybookInk)
            .padding(.horizontal, 17).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: shape)
            .overlay { shape.strokeBorder(Color.journalAccent.opacity(0.5)).allowsHitTesting(false) }
    }
}

extension SpendingFilter {
    var itemLabel: String {
        if let category = selection.category { return category.title }
        return labels.isEmpty ? "All expenses" : labels.formatted(.list(type: .and).locale(Locale(identifier: "en")))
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
                .font(.journal(.title)).foregroundStyle(Color.daybookInk)
                .accessibilityIdentifier(metric == .count ? "chatCount" : "chatListCount")
        } else if metric == .exists {
            let matches = count == 1 ? "one recorded purchase" : "\(count) recorded purchases"
            Text(count == 0 ? "I found no confirmed matches." : "I found \(matches).")
                .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                .accessibilityIdentifier("chatExists")
        } else if metric == .unitPrice {
            Text(count == 0 ? "No measured purchase found. Include a quantity like 2 L when you log an item."
                 : "Latest measured price")
                .font(count == 0 ? .subheadline : .journalMeta(.caption))
                .foregroundStyle(count == 0 ? Color.journalBody : Color.accentColor)
        } else if count == 0 {
            Text(report.isComplete ? "No recorded expenses for this period." : "No confirmed expenses yet.")
                .accessibilityIdentifier("chatEmpty")
        } else if metric == .first || metric == .latest {
            Text(metric == .first ? "First recorded purchase" : "Most recent purchase")
                .font(.journalMeta(.caption)).tracking(0.6).textCase(.uppercase)
                .foregroundStyle(Color.accentColor)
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
                            .foregroundStyle(Color.journalBody)
                            .fixedSize(horizontal: false, vertical: true)
                        if report.purchases.isEmpty {
                            Text("No confirmed expenses").font(.journal(.headline))
                        } else {
                            SpendingAmounts(report: report, identifier: identifier, font: .journal(.title))
                        }
                    }
                    Spacer(minLength: 0)
                    if !report.purchases.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold()).foregroundStyle(Color.journalBody)
                            .accessibilityHidden(true)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(report.purchases.isEmpty)
            .accessibilityHint(report.purchases.isEmpty ? "" : "Inspect the purchases in this total")
            .accessibilityIdentifier(identifier)
            .sheet(isPresented: $showingSources) {
                SavedPurchases(ledger: ledger, report: report, scope: filter.comparisonLabel)
                    .modifier(PrivacyCover())
            }
            SpendingGaps(report: report)
                .labelStyle(.titleOnly)
                .font(.footnote).foregroundStyle(Color.journalPending)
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
                .font(.footnote).foregroundStyle(Color.journalBody)
        } else if changes.isEmpty {
            Text("I need a recorded amount in the same currency on each side to compare.")
                .font(.footnote).foregroundStyle(Color.journalBody)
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
                    Text(verbatim: scope).font(.subheadline).foregroundStyle(Color.journalBody)
                    SpendingGaps(report: report)
                        .labelStyle(.titleOnly).font(.footnote).foregroundStyle(Color.journalPending)
                }
                .listRowBackground(Color.paper)
                .listRowSeparatorTint(Color.journalRuleSoft)
                Section("Included expenses · \(report.purchases.count)") {
                    ForEach(report.purchases) { purchase in
                        SpendingSourceLink(purchase: purchase, identifier: "originalSource") {
                            inspecting = purchase
                        }
                    }
                }
                .listRowBackground(Color.paper)
                .listRowSeparatorTint(Color.journalRuleSoft)
            }
            .scrollContentBackground(.hidden)
            .background(Color.conversation)
            .navigationTitle("Spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase, historical: true)
                    .modifier(PrivacyCover())
            }
        }
        .presentationBackground(Color.conversation)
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
                .font(.journal(.title2)).foregroundStyle(Color.daybookInk)
        } else {
            SpendingAmounts(report: report, identifier: identifier)
            Text(report.isComplete ? "Confirmed spending" : "Confirmed spending so far")
                .font(.subheadline).foregroundStyle(Color.journalBody)
        }
    }
}

private struct SpendingAmounts: View {
    let report: SpendingReport
    let identifier: String
    var font: Font = .journal(.largeTitle)

    var body: some View {
        let amounts = report.amounts
        ForEach(amounts.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
            if let value = amounts[currency] {
                let number = Text(verbatim: currency.journalAmount(value)).font(font)
                let suffix = Text(verbatim: currency.code).font(.journalMeta(.subheadline))
                    .foregroundStyle(Color.journalBody)
                Text("\(number) \(suffix)")
                    .foregroundStyle(Color.daybookInk)
                    .monospacedDigit().minimumScaleFactor(0.6)
                    .accessibilityLabel(Text(verbatim: "\(currency.code) \(currency.formatted(value))"))
                    .accessibilityIdentifier("\(identifier)-\(currency.code)")
            }
        }
    }
}

struct SpendingGaps: View {
    let report: SpendingReport

    var body: some View {
        if !report.missing.isEmpty {
            Label("No matching purchase for \(report.missing.joined(separator: ", ")).",
                  systemImage: "magnifyingglass")
                .accessibilityIdentifier("missingItems")
        }
        ForEach(report.pending) { draft in
            let name = [draft.item, draft.variety, draft.shop].compactMap { $0 }.joined(separator: " · ")
            Label("\(name) is pending. Finish saving it in your ledger.",
                  systemImage: "clock")
                .accessibilityIdentifier("pendingExpense")
        }
        ForEach(report.priceCards.indices, id: \.self) { index in
            let name = [report.priceCards[index], report.priceCardDetails[index]].compactMap { $0 }.joined(separator: " · ")
            Label("\(name) still needs a price.",
                  systemImage: "clock")
                .accessibilityIdentifier("pendingExpense")
        }
        if report.unfinishedCount > 0 {
            Label("Some entries are unfinished. These totals may change.",
                  systemImage: "clock")
                .accessibilityIdentifier("unfinishedExpenses")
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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    details.fixedSize()
                    JournalLeader()
                    price.fixedSize()
                }
                VStack(alignment: .leading, spacing: 3) { details; price }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.daybookInk)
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
            Text(verbatim: purchase.itemWithVariety).font(.callout).foregroundStyle(Color.daybookInk)
            let quantity = localizedQuantity(purchase.quantity)
            let day = dayLabel(purchase.paidDay, today: "")
            Text(verbatim: [purchase.shop ?? "", quantity, day].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Color.journalBody)
        }
    }

    private var price: some View {
        ExpensePrices(current: purchase, history: history)
    }
}
