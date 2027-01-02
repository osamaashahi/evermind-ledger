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

extension SpendingFilter {
    var periodLabel: String {
        switch period {
        case .all: return "All dates"
        case .day: return dayLabel(day, today: "")
        case .range:
            if first == last { return dayLabel(first, today: "") }
            if let start = PurchaseDay.date(first), let end = PurchaseDay.date(last), start < end {
                return (start..<end).formatted(.interval.day().month(.abbreviated).year())
            }
            return "\(dayLabel(first, today: "")) – \(dayLabel(last, today: ""))"
        }
    }
}

struct ItemPicker: View {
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
