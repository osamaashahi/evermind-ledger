import SwiftUI

struct JournalFilters: View {
    @Binding var filter: SpendingFilter
    @State private var customDates = false
    @Environment(\.dynamicTypeSize) private var size

    private var periodName: String {
        if filter.period == .day { return "Today" }
        if filter.period == .range, filter.last == PurchaseDay.key(.now),
           filter.first == PurchaseDay.offset(filter.last, by: -6) { return "Last 7 days" }
        return filter.periodLabel
    }

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Menu {
                Button("All dates") { filter.period = .all }
                Button("Today") {
                    filter.day = PurchaseDay.key(.now)
                    filter.period = .day
                }
                Button("Last 7 days") {
                    let week = Daybook.Scope.week(ending: PurchaseDay.key(.now)).filter
                    filter.first = week.first
                    filter.last = week.last
                    filter.period = .range
                }
                Button("Date range…") { customDates = true }
            } label: { chip(periodName, icon: "calendar") }
            .accessibilityIdentifier("choosePeriod")
            Menu {
                Button("All categories") { filter.selection = .all }
                ForEach(ExpenseCategory.allCases, id: \.rawValue) { category in
                    Button(category.title) { filter.selection = .category(category) }
                }
            } label: { chip(filter.selection.category?.title ?? (filter.labels.isEmpty ? "All categories" : filter.labels.joined(separator: ", ")), icon: "line.3.horizontal.decrease") }
            .accessibilityIdentifier("chooseCategory")
        }
        .buttonStyle(.borderless)
        .sheet(isPresented: $customDates) {
            JournalDates(filter: $filter).modifier(PrivacyCover())
        }
    }

    private func chip(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.caption2)
        }
        .font(.footnote.weight(.medium)).foregroundStyle(Color.journalBody)
        .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 42)
        .ledgerPanel()
    }
}

private struct JournalDates: View {
    @Binding var filter: SpendingFilter
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date

    init(filter: Binding<SpendingFilter>) {
        _filter = filter
        _start = State(initialValue: PurchaseDay.date(filter.wrappedValue.first) ?? .now)
        _end = State(initialValue: PurchaseDay.date(filter.wrappedValue.last) ?? .now)
    }

    var body: some View {
        VStack(spacing: 18) {
            DaybookSheetTitle(title: "Date range")
            DatePicker("From", selection: $start, in: ...end, displayedComponents: .date)
            DatePicker("Through", selection: $end, in: start..., displayedComponents: .date)
            Button("Apply dates") {
                filter.first = PurchaseDay.key(start)
                filter.last = PurchaseDay.key(end)
                filter.period = .range
                dismiss()
            }.buttonStyle(LedgerButtonStyle())
        }
        .padding(20).presentationDetents([.medium, .large]).presentationBackground(Color.conversation)
    }
}

struct SpendingSheet: View {
    let ledger: LedgerSession
    let search: String
    let showExpenses: ((Daybook.Scope) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var filter: SpendingFilter
    @State private var choosingItems = false
    @State private var inspecting: Purchase?
    @State private var trends = false
    @State private var question = ""
    @State private var answer: String?

    init(ledger: LedgerSession, filter: SpendingFilter = SpendingFilter(),
         search: String = "", showExpenses: ((Daybook.Scope) -> Void)? = nil) {
        self.ledger = ledger
        self.search = search
        self.showExpenses = showExpenses
        _filter = State(initialValue: filter)
    }

    private var scope: Daybook.Scope { Daybook.Scope(text: search, filter: filter) }

    var body: some View {
        NavigationStack {
            List {
                JournalFilters(filter: $filter)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if !ItemName.key(search).isEmpty, let snapshot = ledger.snapshot {
                    let matches = Daybook(snapshot).matching(scope)
                    Text("Matching “\(search)”").font(.footnote).listRowBackground(Color.clear)
                    if let totals = matches.totals {
                        summary(matches.purchases, totals: totals, pending: matches.pending)
                    } else {
                        Text(SpendingError.overflow.localizedDescription)
                    }
                } else {
                    LiveSpending(ledger: ledger, filter: filter) { report in
                        summary(report.purchases, totals: report.amounts, pending: 0)
                        if !report.isComplete {
                            SpendingGaps(report: report)
                                .font(.subheadline).foregroundStyle(Color.journalPending)
                                .listRowBackground(Color.journalPendingFill)
                        }
                    }
                }
            }
            .ledgerList("Spending")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Trends") { trends = true }.accessibilityIdentifier("trends")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { askBar }
            .sheet(isPresented: $choosingItems) {
                ItemPicker(filter: $filter, snapshot: ledger.snapshot).modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase).modifier(PrivacyCover())
            }
            .sheet(isPresented: $trends) {
                if let snapshot = ledger.snapshot,
                   let currency = snapshot.currency ?? snapshot.purchases.first?.currency ?? ledger.entryCurrency() {
                    TrendsView(snapshot: snapshot, currency: currency).modifier(PrivacyCover())
                } else {
                    Text("Choose a currency and save an expense to see monthly spending.")
                        .padding().presentationDetents([.medium])
                }
            }
            .sheet(isPresented: Binding(get: { answer != nil }, set: { if !$0 { answer = nil } })) {
                if let text = answer, let snapshot = ledger.snapshot {
                    let request = ChatInput(text: text, day: PurchaseDay.key(.now), format: AmountFormat(), currency: snapshot.currency)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            DaybookSheetTitle(title: "Spending", editQuestion: { answer = nil })
                            SpendingResult(ledger: ledger, query: JournalIntent.lookup(request, known: snapshot.knownNames),
                                           question: text) { answer = nil }
                        }.padding(20)
                    }.presentationBackground(Color.conversation).modifier(PrivacyCover())
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if filter.period == .day { filter.day = PurchaseDay.key(.now) }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
    }

    private var askBar: some View {
        HStack {
            Image(systemName: "bubble.left")
            TextField("Ask about your journal…", text: $question)
                .submitLabel(.search).onSubmit(ask)
            Button("Ask", action: ask)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(14).ledgerPanel().padding(.horizontal, 16).padding(.vertical, 8)
        .background(Color.conversation)
    }

    private func ask() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { answer = trimmed }
    }

    @ViewBuilder private func summary(_ purchases: [Purchase], totals: [LedgerCurrency: Int64], pending: Int) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 5) {
                Text(filter.periodLabel).ledgerSectionLabel()
                ForEach(totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { code in
                    let value = totals[code, default: 0]
                    let number = Text(verbatim: code.journalAmount(value)).font(.journal(.largeTitle))
                    let suffix = Text(verbatim: code.code).font(.journalMeta(.subheadline))
                    Text("\(number) \(suffix)").monospacedDigit()
                        .accessibilityLabel(Text(verbatim: "\(code.code) \(code.formatted(value))"))
                        .accessibilityIdentifier("spending-\(code.code)")
                }
                Text("\(purchases.count) paid").font(.footnote).foregroundStyle(Color.journalMuted)
                if pending > 0 { Text("\(pending) pending excluded").font(.footnote).foregroundStyle(Color.journalPending) }
            }
            if ItemName.key(search).isEmpty {
                Button(filter.labels.isEmpty ? "All items" : filter.labels.joined(separator: ", ")) { choosingItems = true }
                    .font(.subheadline).accessibilityIdentifier("chooseItems")
            }
        }.ledgerRows()
        if !purchases.isEmpty, let showExpenses {
            SpendingBreakdown(scope: scope, purchases: purchases, show: showExpenses)
            Button("View expenses") { showExpenses(scope) }
                .accessibilityIdentifier("viewExpenses").listRowBackground(Color.clear)
        }
        if showExpenses == nil || !filter.labels.isEmpty {
            Section {
                ForEach(purchases) { purchase in
                    SpendingSourceLink(purchase: purchase, identifier: "source",
                                       history: ledger.snapshot?.editHistory[purchase.id] ?? []) {
                        inspecting = purchase
                    }
                }
            } header: { Text("Included expenses · \(purchases.count)").ledgerSectionLabel() }
            .ledgerRows()
        }
    }
}

private extension ExpenseCategory {
    var journalSymbol: String {
        switch self {
        case .groceries: return "basket"
        case .dining: return "fork.knife"
        case .car: return "car"
        case .utilities: return "bolt"
        case .transport: return "bus"
        case .household: return "house"
        case .health: return "heart"
        case .shopping: return "bag"
        case .entertainment: return "film"
        case .education: return "book"
        case .other: return "tag"
        }
    }
}

private struct SpendingBreakdown: View {
    let scope: Daybook.Scope
    let purchases: [Purchase]
    let show: (Daybook.Scope) -> Void

    var body: some View {
        let groups = Dictionary(grouping: purchases, by: \.currency)
        ForEach(groups.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
            let rows = groups[currency, default: []]
            if scope.filter.period == .range, PurchaseDay.offset(scope.filter.first, by: 6) == scope.filter.last {
                week(rows, currency: currency).listRowBackground(Color.clear)
            }
            if scope.filter.labels.isEmpty {
                let categories = Dictionary(grouping: rows, by: \.category)
                Section {
                    ForEach(categories.keys.sorted(by: { $0.title < $1.title }), id: \.rawValue) { category in
                        if let amounts = try? categories[category, default: []].subtotals() {
                            Button { show(scope.narrowed(to: category)) } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    Image(systemName: category.journalSymbol).accessibilityHidden(true)
                                    Text(category.title)
                                    JournalLeader()
                                    Text(currency.journalAmount(amounts[currency, default: 0])).font(.journal(.headline))
                                    Image(systemName: "chevron.right").font(.caption)
                                }
                                .foregroundStyle(Color.daybookInk)
                            }.accessibilityIdentifier("breakdown-\(category.rawValue)")
                        }
                    }
                } header: { Text("By category · \(currency.code)").ledgerSectionLabel() }
                .ledgerRows()
            }
        }
    }

    private func week(_ rows: [Purchase], currency: LedgerCurrency) -> some View {
        let days = Daybook.strip(selected: scope.filter.last, today: scope.filter.last)
        // Each day is a subset of a checked, nonnegative single-currency total.
        let amounts = Dictionary(grouping: rows, by: \.paidDay).mapValues { $0.reduce(Int64(0)) { $0 + $1.amountMinor } }
        let peak = max(1, amounts.values.max() ?? 0)
        return HStack(alignment: .bottom) {
            ForEach(days, id: \.self) { day in
                let value = amounts[day, default: 0]
                Button {
                    var selected = scope
                    selected.filter.period = .range
                    selected.filter.first = day
                    selected.filter.last = day
                    show(selected)
                } label: {
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(day == days.last ? Color.journalAccent : Color.journalBody.opacity(0.7))
                            .frame(width: 21, height: max(1, 100 * CGFloat(value) / CGFloat(peak)))
                        Text(PurchaseDay.date(day)?.formatted(.dateTime.weekday(.abbreviated)) ?? day)
                            .font(.journalMeta(.caption2)).minimumScaleFactor(0.6).lineLimit(1)
                    }.frame(maxWidth: .infinity)
                }
                .accessibilityLabel(Text(verbatim: "\(day), \(currency.code) \(currency.formatted(value))"))
            }
        }.buttonStyle(.borderless)
    }
}

extension SpendingFilter {
    var periodLabel: String {
        switch period {
        case .all: return "All dates"
        case .day: return dayLabel(day, today: "")
        case .range:
            if first == last { return dayLabel(first, today: "") }
            return "\(dayLabel(first, today: "")) – \(dayLabel(last, today: ""))"
        }
    }
}

private struct ItemPicker: View {
    @Binding var filter: SpendingFilter
    @State private var draft: SpendingFilter
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    private let available: [String]

    init(filter: Binding<SpendingFilter>, snapshot: LedgerSnapshot?) {
        _filter = filter
        _draft = State(initialValue: filter.wrappedValue)
        let names = (snapshot?.purchases.map(\.item) ?? []) + (snapshot?.pending.map(\.item) ?? [])
        let unpriced = snapshot?.waitingForPrice.map(\.item) ?? []
        available = ItemName.unique(filter.wrappedValue.labels + names + unpriced).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    var body: some View {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let choices = ItemName.unique(available + draft.labels)
        NavigationStack {
            List {
                Button {
                    draft.selection = .all
                    search = ""
                } label: {
                    choice("All items", selected: draft.selection == .all)
                }
                .accessibilityIdentifier("allItems")
                .ledgerRows()
                Section {
                    if !term.isEmpty && !choices.contains(where: { ItemName.identity($0) == ItemName.identity(term) }) {
                        Button {
                            draft.toggle(term)
                        } label: {
                            Label("Include “\(term)”", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("includeName")
                    }
                    ForEach(choices.filter { term.isEmpty || $0.localizedCaseInsensitiveContains(term)
                        || ItemName.identity($0) == ItemName.identity(term) }, id: \.self) { name in
                        Button {
                            draft.toggle(name)
                        } label: {
                            choice(name, selected: draft.contains(name))
                        }
                        .accessibilityIdentifier("select-\(name)")
                    }
                } header: {
                    Text("Choose one or more").ledgerSectionLabel()
                } footer: {
                    Text("Search to include a name that isn’t listed. Only matching expenses will count.")
                        .foregroundStyle(Color.journalBody)
                }
                .ledgerRows()
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Find or add an item name")
            .ledgerList("Items")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        filter.selection = draft.selection
                        dismiss()
                    }
                    .disabled(draft.selection == .named([]) || draft.selection.category != nil)
                    .accessibilityIdentifier("applyItems")
                }
            }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
    }

    private func choice(_ name: String, selected: Bool) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.daybookInk)
            Spacer()
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(selected ? Color.accentColor : Color.journalMuted)
        }
        .frame(minHeight: 34)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
