import SwiftUI

struct SpendingSheet: View {
    let ledger: LedgerSession
    @Environment(\.dismiss) private var dismiss
    @State private var filter = SpendingFilter()
    @State private var choosingItems = false
    @State private var inspecting: Purchase?
    @State private var result: Result<SpendingReport, Error>?
    @State private var loaded: Request?
    @State private var retry = 0

    private struct Request: Equatable {
        let filter: SpendingFilter
        let version: Int
        let retry: Int
    }

    var body: some View {
        let request = Request(filter: filter, version: ledger.version, retry: retry)
        NavigationStack {
            List {
                controls
                if loaded == request, let result {
                    switch result {
                    case .success(let report):
                        summary(report)
                        sources(report.purchases)
                    case .failure(let error):
                        Section {
                            Text(error.localizedDescription)
                            Button("Try again") { retry += 1 }
                        }
                    }
                } else {
                    ProgressView("Checking expenses…")
                }
            }
            .navigationTitle("Spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: request) {
                do {
                    let report = try await ledger.spending(request.filter.query())
                    guard !Task.isCancelled else { return }
                    result = .success(report)
                } catch {
                    guard !Task.isCancelled else { return }
                    result = .failure(error)
                }
                loaded = request
            }
            .sheet(isPresented: $choosingItems) {
                ItemPicker(filter: $filter, snapshot: ledger.snapshot).modifier(PrivacyCover())
            }
            .sheet(item: $inspecting) { purchase in
                SourceSheet(ledger: ledger, purchase: purchase).modifier(PrivacyCover())
            }
        }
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
            Button {
                choosingItems = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "line.3.horizontal.decrease")
                    Text(filter.selection == .all ? "All items" : filter.labels.joined(separator: ", "))
                        .foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("chooseItems")
        }
    }

    private func date(_ key: Binding<String>) -> Binding<Date> {
        Binding(get: { PurchaseDay.date(key.wrappedValue) ?? .now },
                set: { key.wrappedValue = PurchaseDay.key($0) })
    }

    private func summary(_ report: SpendingReport) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Current").font(.subheadline.bold())
                    Spacer()
                    Text(periodLabel).font(.subheadline).multilineTextAlignment(.trailing)
                }
                .foregroundStyle(Color.mist)
                if report.purchases.isEmpty {
                    Text(report.isComplete ? "No recorded purchases" : "No confirmed matches")
                        .font(.title3.bold())
                } else {
                    ForEach(report.totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
                        if let amount = report.totals[currency] {
                            Text("\(currency.code) \(currency.formatted(amount))")
                                .font(.system(.title, design: .rounded, weight: .bold))
                                .monospacedDigit().minimumScaleFactor(0.6)
                                .accessibilityIdentifier("spending-\(currency.code)")
                        }
                    }
                    Text(report.isComplete ? "Confirmed spending" : "Confirmed spending so far")
                        .font(.subheadline).foregroundStyle(Color.mist)
                }
            }
            .foregroundStyle(.white)
            .padding(.vertical, 8)
            .listRowBackground(Color.pine)
            if !report.missing.isEmpty {
                Label("No match for \(report.missing.joined(separator: ", ")) in these dates.",
                      systemImage: "magnifyingglass").accessibilityIdentifier("missingItems")
            }
            ForEach(report.pending) { draft in
                Label("\(draft.item) is pending. Finish saving it in your ledger.", systemImage: "clock")
                    .accessibilityIdentifier("pendingExpense")
            }
            if report.unfinishedCount > 0 {
                Label("Some changes are unfinished. These totals may change.", systemImage: "clock")
            }
        }
    }

    private var periodLabel: String {
        switch filter.period {
        case .all: return "All dates"
        case .day: return dayLabel(filter.day, today: "")
        case .range: return "\(dayLabel(filter.first, today: "")) – \(dayLabel(filter.last, today: ""))"
        }
    }

    @ViewBuilder private func sources(_ purchases: [Purchase]) -> some View {
        if !purchases.isEmpty {
            Section("Included expenses · \(purchases.count)") {
                ForEach(purchases) { purchase in
                    Button {
                        inspecting = purchase
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(purchase.item).font(.headline).multilineTextAlignment(.leading)
                                Text(dayLabel(purchase.paidDay, today: ""))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(purchase.price).fontWeight(.medium).monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(.primary)
                        .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("View the saved entry and its history")
                    .accessibilityIdentifier("source-\(purchase.item)")
                }
            }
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
        available = ItemName.unique(filter.wrappedValue.labels + names).sorted {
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
                Section {
                    if !term.isEmpty && !choices.contains(where: { ItemName.identity($0) == ItemName.identity(term) }) {
                        Button {
                            draft.toggle(term)
                            search = ""
                        } label: {
                            Label("Include “\(term)”", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("includeName")
                    }
                    ForEach(choices.filter { term.isEmpty || $0.localizedCaseInsensitiveContains(term)
                        || ItemName.identity($0) == ItemName.identity(term) }, id: \.self) { name in
                        Button {
                            draft.toggle(name)
                            search = ""
                        } label: {
                            choice(name, selected: draft.contains(name))
                        }
                        .accessibilityIdentifier("select-\(name)")
                    }
                } header: {
                    Text("Choose one or more")
                } footer: {
                    Text("Search to include a name that isn’t listed. Only matching expenses will count.")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Find or add an item name")
            .navigationTitle("Items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        filter = draft
                        dismiss()
                    }
                    .disabled(draft.selection == .named([]) || !term.isEmpty)
                    .accessibilityIdentifier("applyItems")
                }
            }
        }
    }

    private func choice(_ name: String, selected: Bool) -> some View {
        HStack {
            Text(name).foregroundStyle(.primary)
            Spacer()
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(selected ? Color.accentColor : .secondary)
        }
        .frame(minHeight: 34)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
