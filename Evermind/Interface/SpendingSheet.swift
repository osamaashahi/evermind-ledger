import SwiftUI

struct SpendingSheet: View {
    let ledger: LedgerSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var filter: SpendingFilter
    @State private var choosingItems = false
    @State private var inspecting: Purchase?

    init(ledger: LedgerSession, filter: SpendingFilter = SpendingFilter()) {
        self.ledger = ledger
        _filter = State(initialValue: filter)
    }

    var body: some View {
        NavigationStack {
            List {
                controls
                LiveSpending(ledger: ledger, filter: filter) { report in
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Current").ledgerSectionLabel()
                                Spacer()
                                Text(filter.periodLabel).font(.footnote).multilineTextAlignment(.trailing)
                            }
                            .foregroundStyle(Color.journalBody)
                            SpendingBalance(report: report, identifier: "spending")
                        }
                        .padding(.vertical, 8)
                        SpendingGaps(report: report)
                            .font(.subheadline)
                            .foregroundStyle(Color.journalPending)
                            .listRowBackground(Color.journalPendingFill)
                    }
                    .ledgerRows()
                    if !report.purchases.isEmpty {
                        Section {
                            ForEach(report.purchases) { purchase in
                                SpendingSourceLink(purchase: purchase, identifier: "source",
                                                   history: ledger.snapshot?.editHistory[purchase.id] ?? []) {
                                    inspecting = purchase
                                }
                            }
                        } header: {
                            Text("Included expenses · \(report.purchases.count)").ledgerSectionLabel()
                        }
                        .ledgerRows()
                    }
                }
            }
            .ledgerList("Spending")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $choosingItems) {
                ItemPicker(filter: $filter, snapshot: ledger.snapshot).modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase).modifier(PrivacyCover())
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if filter.period == .day { filter.day = PurchaseDay.key(.now) }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
    }

    @ViewBuilder private var controls: some View {
        Section {
            Picker("Purchase dates", selection: $filter.period) {
                Text("All dates").tag(SpendingFilter.Period.all)
                Text("Today").tag(SpendingFilter.Period.day)
                Text("Range").tag(SpendingFilter.Period.range)
            }
            .pickerStyle(.segmented)
            .onChange(of: filter.period) { _, period in
                if period == .day { filter.day = PurchaseDay.key(Date()) }
            }
            if filter.period == .range {
                DatePicker("From", selection: date($filter.first),
                           in: ...date($filter.last).wrappedValue, displayedComponents: .date)
                DatePicker("Through", selection: date($filter.last),
                           in: date($filter.first).wrappedValue..., displayedComponents: .date)
            }
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button {
                    choosingItems = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Color.accentColor)
                        Text(filter.labels.isEmpty ? "All items" : filter.labels.joined(separator: ", "))
                            .foregroundStyle(Color.daybookInk).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.journalBody)
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("chooseItems")
                .buttonStyle(.borderless)
                categoryMenu
            }
        }
        .ledgerRows()
    }

    private var categoryMenu: some View {
        let selected = filter.selection.category
        return Menu {
            Picker("Category", selection: Binding(
                get: { filter.selection.category },
                set: { filter.selection = $0.map(SpendingQuery.Selection.category) ?? .all }
            )) {
                Text("All categories").tag(ExpenseCategory?.none)
                ForEach(ExpenseCategory.allCases) { category in
                    Text(category.title).tag(Optional(category))
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selected?.title ?? "Category")
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 34)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Filter by category")
        .accessibilityValue(selected?.title ?? "All categories")
        .accessibilityIdentifier("chooseCategory")
    }

    private func date(_ key: Binding<String>) -> Binding<Date> {
        Binding(get: { PurchaseDay.date(key.wrappedValue) ?? .now },
                set: { key.wrappedValue = PurchaseDay.key($0) })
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
