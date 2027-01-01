import SwiftUI
import UIKit

enum JournalPage: Hashable {
    case day, all, pending, message(UUID)
}

enum JournalAction {
    case page(JournalPage), sheet(ConversationSheet), example(String), day(String), change(LedgerSession.Change)
    case remove(Purchase), deletePending(Daybook.Entry)
}

/// Keep the last visible entry on each screen while visiting another one.
/// Search has its own position so clearing it restores the full timeline.
struct JournalNavigation {
    fileprivate var positions: [JournalPage: Daybook.Position] = [:]
    fileprivate var day: String?
    fileprivate var search = ""
    fileprivate var matchPosition: Daybook.Position?

    func pastSummary(on selected: String) -> Bool {
        guard day == selected, let position = positions[.day] else { return false }
        return position.id != "summary"
    }
}

struct LedgerScreen: View {
    let snapshot: LedgerSnapshot
    let page: JournalPage
    let today: String
    let selected: String
    let canSuggest: Bool
    let focus: FocusState<Bool>.Binding
    let searchFocus: FocusState<Bool>.Binding
    let highlighted: Set<UUID>
    @Binding var navigation: JournalNavigation
    let perform: (JournalAction) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var searching: Bool {
        get { searchFocus.wrappedValue }
        nonmutating set { searchFocus.wrappedValue = newValue }
    }
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 57
    @State private var book: Daybook?
    @State private var searchResults: Daybook.Search?
    @State private var deletingPending: Daybook.Entry?

    // Rebuild the day index after a committed change, never on each keystroke.
    var body: some View {
        let index = book ?? Daybook(snapshot)
        let matches = page == .all && book == nil ? index.search(navigation.search) : searchResults
        VStack(spacing: 0) {
            if page == .all {
                VStack(spacing: 6) {
                    timelineHeading
                    searchField
                }
                .padding(.horizontal, 22).padding(.bottom, 6)
                .overlay { if focus.wrappedValue { dismissKeyboard } }
            }
            journalList(index, matches: matches)
        }
        .foregroundStyle(Color.daybookInk)
        .alert("Delete pending entry?", isPresented: Binding(
            get: { deletingPending != nil }, set: { if !$0 { deletingPending = nil } }
        ), presenting: deletingPending) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { perform(.deletePending(entry)) }
                .accessibilityIdentifier("confirmDeletePending")
        } message: { entry in
            Text(verbatim: "\(entry.item) and its history will be permanently deleted. Your spending won’t change.")
        }
        .onChange(of: snapshot, initial: true) { _, new in
            let latest = Daybook(new)
            book = latest
            searchResults = page == .all ? latest.search(navigation.search) : nil
        }
    }

    private func journalList(_ index: Daybook, matches: Daybook.Search?) -> some View {
        let filtered = matches != nil
        let savedPosition = filtered ? navigation.matchPosition : navigation.positions[page]
        let keyboardUp = focus.wrappedValue || searching
        return ScrollViewReader { proxy in
            List {
                Group {
                    if page == .day {
                        dayContent(index)
                    } else {
                        timeline(index, matches: matches)
                    }
                }
                // Set the cell insets on the list's direct content. Adding padding
                // inside each cell can compound the system margins on iPhone.
                .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .listRowSpacing(0)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            .contentMargins(.bottom, 16, for: .scrollContent)
            .coordinateSpace(name: "journalList")
            .scrollDismissesKeyboard(.interactively)
            // Rows ignore the first tap while typing. Keep the list itself
            // interactive for keyboard dragging and taps below the last row.
            .simultaneousGesture(TapGesture().onEnded {
                if keyboardUp {
                    focus.wrappedValue = false
                    searching = false
                }
            }, including: keyboardUp ? .all : .subviews)
            .onChange(of: filtered, initial: true) {
                guard page != .day || navigation.day == selected else { return }
                guard let savedPosition else { return }
                let days: [Daybook.Day]
                switch page {
                case .day: days = [index.day(selected)]
                case .pending: days = index.unfinished
                default: days = matches?.days ?? index.days
                }
                if let id = savedPosition.target(in: days) { proxy.scrollTo(id, anchor: .top) }
            }
            .onChange(of: selected) {
                if page == .day {
                    navigation.day = selected
                    navigation.positions[.day] = Daybook.Position("summary")
                    proxy.scrollTo("summary", anchor: .top)
                }
            }
            .onChange(of: navigation.search) { _, term in
                guard page == .all else { return }
                searchResults = index.search(term)
                if searchResults != nil && navigation.matchPosition?.id != "matches" {
                    navigation.matchPosition = Daybook.Position("matches")
                    if filtered { proxy.scrollTo("matches", anchor: .top) }
                }
            }
        }
    }

    private func listRow(_ id: String, in group: Daybook.Day? = nil, filtered: Bool = false) -> JournalListRow {
        JournalListRow(id: id, keyboardUp: focus.wrappedValue || searching) {
            if filtered {
                if navigation.matchPosition?.id != id {
                    navigation.matchPosition = Daybook.Position(id, in: group)
                }
            } else {
                if page == .day && navigation.day != selected { navigation.day = selected }
                if navigation.positions[page]?.id != id {
                    navigation.positions[page] = Daybook.Position(id, in: group)
                }
            }
        }
    }

    private var dismissKeyboard: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture {
                focus.wrappedValue = false
                searching = false
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private func dayContent(_ index: Daybook) -> some View {
        let day = index.day(selected)
        VStack(spacing: 0) {
            summary(day)
            strip(index)
        }
        .contentShape(Rectangle())
        .modifier(DaySwipe { delta in
            guard !focus.wrappedValue,
                  let next = PurchaseDay.offset(selected, by: delta < 0 ? 1 : -1),
                  next <= today else { return }
            perform(.day(next))
        })
        .buttonStyle(.plain)
        .modifier(listRow("summary"))
        sectionHeading(day).buttonStyle(.plain).modifier(listRow("dayHeading"))
        if day.entries.isEmpty { emptyDay.buttonStyle(.borderless).modifier(listRow("empty")) }
        else { rows(day, totals: day.totals) }
        if day.pending == 0 && snapshot.pendingCount > 0 {
            Button("Pending · \(snapshot.pendingCount)") { perform(.page(.pending)) }
                .font(.subheadline).frame(minHeight: 44)
                .buttonStyle(.borderless).modifier(listRow("pending"))
        }
    }

    @ViewBuilder private func timeline(_ index: Daybook, matches: Daybook.Search?) -> some View {
        let groups = page == .pending ? index.unfinished : matches?.days ?? index.days
        if page == .pending { timelineHeading.modifier(listRow("pendingHeading")) }
        if let matches {
            searchSummary(matches).modifier(listRow("matches", filtered: true))
        } else if groups.isEmpty {
            Text(page == .pending ? "All caught up." : "Your expenses will appear here.")
                .foregroundStyle(Color.journalBody).padding(.vertical, 24)
                .modifier(listRow("empty"))
        }
        ForEach(groups) { group in
            dateHeading(group).modifier(listRow(group.id, in: group, filtered: matches != nil))
            rows(group, totals: group.totals, filtered: matches != nil)
        }
    }

    private func summary(_ day: Daybook.Day) -> some View {
        let totals = day.totals
        let codes = totals?.keys.sorted { $0.code < $1.code } ?? []
        let compact = codes.count > 1 ||
            codes.contains { $0.journalAmount(totals?[$0] ?? 0).count > 8 }
        return VStack(alignment: .leading, spacing: 0) {
            Button { perform(.sheet(.dates)) } label: {
                HStack(spacing: 5) {
                    Text(stamp(selected, full: true))
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.journalMeta(.caption))
                .textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 44)
                .shadow(color: .conversation, radius: 2)
            }
            .accessibilityIdentifier("chooseDate")
            Button { perform(.sheet(.spending)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if let totals {
                        if totals.isEmpty {
                            figure(0, currency: snapshot.currency, compact: compact)
                        } else {
                            ForEach(codes, id: \.code) { currency in
                                figure(totals[currency, default: 0], currency: currency, compact: compact)
                            }
                        }
                    } else { Text("Total unavailable").font(.headline) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dayTotal")
            .accessibilityLabel(Text(verbatim: spokenTotal(totals)))
            .accessibilityHint("See the expenses included in this total")
            HStack(spacing: 9) {
                Text(day.entries.count == 1 ? "1 entry" : "\(day.entries.count) entries")
                    .foregroundStyle(Color.journalBody)
                if day.pending > 0 {
                    Text("·").foregroundStyle(Color.journalBody)
                    Button { perform(.page(.pending)) } label: {
                        HStack(spacing: 3) {
                            Text("\(day.pending) pending")
                            Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
                        }.frame(minHeight: 44)
                    }
                    .foregroundStyle(Color.journalPending)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("pendingCount")
                }
            }
            .font(.footnote)
            .frame(minHeight: 40)
        }
        .padding(.vertical, 5)
        .frame(minHeight: 157, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            JournalLandscape()
                .frame(maxWidth: .infinity, maxHeight: 180, alignment: .trailing)
                .opacity(compact || typeSize.isAccessibilitySize ? 0.22 : 1)
                .padding(.horizontal, -22)
        }
    }

    private func spokenTotal(_ totals: [LedgerCurrency: Int64]?) -> String {
        guard let totals else { return "Total unavailable" }
        if totals.isEmpty { return snapshot.currency.map { "\($0.code) \($0.formatted(0))" } ?? "0" }
        return totals.sorted { $0.key.code < $1.key.code }.map { currency, amount in
            "\(currency.code) \(currency.formatted(amount))"
        }.joined(separator: ", ")
    }

    private func figure(_ amount: Int64, currency: LedgerCurrency?, compact: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        let size = compact ? amountSize * 2 / 3 : amountSize
        return layout {
            Text(verbatim: currency?.journalAmount(amount) ?? "0")
                .font(.custom("EBGaramond-Medium", fixedSize: size))
                .monospacedDigit()
                .tracking(-1.7)
                .shadow(color: .conversation, radius: 3)
                .minimumScaleFactor(0.25).lineLimit(1)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: amount)
                .accessibilityIdentifier("todayAmount")
            if let currency {
                Text(currency.code).font(.journalMeta(.subheadline)).foregroundStyle(Color.journalBody)
                    .shadow(color: .conversation, radius: 3)
            }
        }
        .foregroundStyle(Color.daybookInk)
    }

    private func strip(_ index: Daybook) -> some View {
        HStack(spacing: 3) {
            ForEach(Daybook.strip(selected: selected, today: today), id: \.self) { key in
                if let date = PurchaseDay.date(key) {
                    let active = selected == key
                    Button { perform(.day(key)) } label: {
                        VStack(spacing: 1) {
                            Text(date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "en"))))
                                .font(.journalMeta(.caption2)).textCase(.uppercase).tracking(0.5)
                                .foregroundStyle(active ? Color.journalOnAction : Color.journalMuted)
                            Text(date.formatted(.dateTime.day())).font(.journal(.callout)).monospacedDigit()
                            Circle().fill(active ? Color.journalAccent : Color.journalMuted)
                                .frame(width: 3, height: 3)
                                .opacity(index.activeDays.contains(key) ? 1 : 0)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(active ? Color.journalOnAction : Color.daybookInk)
                        .background(active ? Color.journalAction : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stamp(key, full: true))
                    .accessibilityValue(index.activeDays.contains(key) ? "Has entries" : "No entries")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("day-\(key)")
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Color.journalRule.frame(height: 1) }
        .overlay(alignment: .bottom) { Color.journalRule.frame(height: 1) }
    }

    private func stamp(_ key: String, full: Bool = false) -> String {
        guard let date = PurchaseDay.date(key) else { return key }
        let style = Date.FormatStyle().weekday(full ? .wide : .abbreviated).month(.abbreviated).day()
            .locale(Locale(identifier: "en_US"))
        return key.prefix(4) == today.prefix(4) ? date.formatted(style) : date.formatted(style.year())
    }

    private func sectionHeading(_ day: Daybook.Day) -> some View {
        HStack {
            Text(day.id == today ? "Today" : stamp(day.id)).font(.journal(.title2))
            Spacer()
            Button {
                if day.id == today { perform(.page(.all)) }
                else { perform(.day(today)) }
            } label: {
                HStack(spacing: 5) {
                    Text(day.id == today ? "All expenses" : "Today")
                    Image(systemName: "chevron.right").font(.caption2)
                }.font(.footnote.weight(.medium)).frame(minHeight: 44)
            }
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier(day.id == today ? "allEntries" : "returnToday")
        }
        .padding(.top, 3).padding(.bottom, 2)
    }

    private var timelineHeading: some View {
        HStack {
            Text(page == .pending ? "Pending" : "All expenses").font(.journal(.title))
            Spacer()
            if searching {
                Button("Done") { searching = false }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
            } else if page == .all && ItemName.key(navigation.search).isEmpty {
                Button("Spending") { perform(.sheet(.allSpending)) }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("showSpending")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.journalMuted)
                .accessibilityHidden(true)
            TextField("Search by item", text: $navigation.search)
                .focused(searchFocus)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search).onSubmit { searching = false }
                .frame(minHeight: 44).accessibilityIdentifier("expenseSearch")
            if !navigation.search.isEmpty {
                Button { navigation.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.journalMuted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Clear search").accessibilityIdentifier("clearExpenseSearch")
            }
        }
        .padding(.leading, 12)
        .ledgerInput(focused: searching, inset: 0)
    }

    private func searchSummary(_ matches: Daybook.Search) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if matches.days.isEmpty {
                Text("No matching expenses.").foregroundStyle(Color.journalBody)
            } else {
                if let totals = matches.totals {
                    if !totals.isEmpty {
                        Text("Spent on matching items").font(.caption).foregroundStyle(Color.journalBody)
                        ForEach(totals.keys.sorted { $0.code < $1.code }, id: \.code) { currency in
                            Text(currency.code + " " + currency.formatted(totals[currency, default: 0]))
                                .font(.journal(.headline)).monospacedDigit()
                                .accessibilityIdentifier("searchTotal-\(currency.code)")
                        }
                    }
                } else {
                    Text("Total unavailable").font(.headline)
                }
                let pending = matches.pending
                if pending > 0 {
                    Text("\(pending) pending · excluded from spending")
                        .font(.footnote).foregroundStyle(Color.journalPending)
                }
            }
        }
        .padding(.top, 12)
    }

    private func dateHeading(_ group: Daybook.Day) -> some View {
        Button { perform(.day(group.id)) } label: {
            HStack {
                Text(group.id == today ? "Today" : stamp(group.id))
                    .font(.journalMeta(.caption)).textCase(.uppercase).tracking(0.7)
                    .foregroundStyle(group.id == today ? Color.accentColor : Color.journalBody)
                Spacer()
                if let totals = group.totals {
                    VStack(alignment: .trailing) {
                        ForEach(totals.keys.sorted { $0.code < $1.code }, id: \.code) { currency in
                            Text(currency.code + " " + currency.formatted(totals[currency, default: 0]))
                                .font(.footnote.weight(.medium)).monospacedDigit()
                        }
                    }
                }
            }
            .frame(minHeight: 44).padding(.top, 4)
        }.buttonStyle(.plain)
    }

    private func rows(_ day: Daybook.Day, totals: [LedgerCurrency: Int64]?, filtered: Bool = false) -> some View {
        // Keep each entry a distinct scroll target, even on days with many expenses.
        ForEach(day.entries) { entry in
            let first = day.entries.first?.id == entry.id
            let last = day.entries.last?.id == entry.id
            let panel = UnevenRoundedRectangle(topLeadingRadius: first ? 11 : 0, bottomLeadingRadius: last ? 11 : 0,
                                              bottomTrailingRadius: last ? 11 : 0, topTrailingRadius: first ? 11 : 0)
            let recent = isHighlighted(entry)
            rowButton(entry, multipleCurrencies: (totals?.count ?? 2) > 1)
                .background {
                    panel.fill(recent ? Color.journalPale : Color.paper)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: recent)
                }
                .clipShape(panel)
                .overlay(alignment: .bottom) {
                    if !last { Color.journalRuleSoft.frame(height: 1).allowsHitTesting(false) }
                }
                .overlay {
                    panel.strokeBorder(Color.journalRule)
                        .padding(.top, first ? 0 : -1).padding(.bottom, last ? 0 : -1)
                        .clipped().allowsHitTesting(false)
                }
                .modifier(listRow(entry.id, in: day, filtered: filtered))
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if !focus.wrappedValue && !searching {
                        // A destructive role would animate removal before confirmation.
                        Button { requestDeletion(entry) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                        .accessibilityIdentifier(entry.isPending ? "swipeDeletePending" : "swipeDeleteExpense")
                    }
                }
        }
    }

    private func rowButton(_ entry: Daybook.Entry, multipleCurrencies: Bool) -> some View {
        Button { open(entry) } label: {
            rowContent(entry, multipleCurrencies: multipleCurrencies)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).multilineTextAlignment(.leading)
        .accessibilityIdentifier(identifier(entry))
        .contextMenu { rowActions(entry) }
    }

    private func isHighlighted(_ entry: Daybook.Entry) -> Bool {
        switch entry {
        case .purchase(let purchase): return highlighted.contains(purchase.id)
        case .missing(_, let part): return highlighted.contains(part.id)
        default: return false
        }
    }

    private func rowActions(_ entry: Daybook.Entry) -> some View {
        Button(entry.isPending ? "Delete pending entry" : "Delete expense", role: .destructive) {
            requestDeletion(entry)
        }
        .accessibilityIdentifier(entry.isPending ? "deletePending" : "deleteExpense")
    }

    @ViewBuilder private func rowContent(_ entry: Daybook.Entry, multipleCurrencies: Bool) -> some View {
        let name = Text(verbatim: entry.item).font(.callout.weight(.medium))
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
        let info = metadata(entry)
        let note = Text(verbatim: info).font(.caption).foregroundStyle(Color.journalMuted)
        if case .purchase(let purchase) = entry {
            let value = multipleCurrencies ? purchase.price : purchase.currency.journalAmount(purchase.amountMinor)
            let price = Text(verbatim: value).font(.journal(.headline)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            VStack(alignment: .leading, spacing: 3) {
                if typeSize.isAccessibilitySize {
                    name
                    price
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        name
                        JournalLeader()
                        price.layoutPriority(1)
                    }
                }
                if !info.isEmpty { note }
            }
        } else {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    name
                    if !info.isEmpty { note }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(actionLabel(entry)).font(.caption.weight(.medium))
                    .foregroundStyle(Color.journalPending)
                    .padding(.vertical, 7).padding(.horizontal, 10)
                    .background(Color.journalPendingFill, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.journalPendingBorder) }
                    .layoutPriority(1)
            }
        }
    }

    private func identifier(_ entry: Daybook.Entry) -> String {
        switch entry {
        case .purchase: return "dayPurchase-\(entry.item)"
        case .missing: return "price-\(entry.item)"
        case .currency: return "resumeSave"
        case .review: return "review-\(entry.id)"
        }
    }

    private func metadata(_ entry: Daybook.Entry) -> String {
        var parts = [localizedQuantity(entry.quantity)].filter { !$0.isEmpty }
        if case .currency(let draft) = entry { parts.append(draft.amount) }
        if let milliseconds = entry.recorded(in: snapshot) {
            parts.append(Date(timeIntervalSince1970: Double(milliseconds) / 1000).formatted(date: .omitted, time: .shortened))
        }
        if entry.wasEdited(in: snapshot) { parts.append("Edited") }
        return parts.joined(separator: " · ")
    }

    private func actionLabel(_ entry: Daybook.Entry) -> String {
        switch entry {
        case .currency: return snapshot.currency == nil ? "Currency" : "Retry"
        case .missing: return "Add price"
        case .review: return "Details needed"
        case .purchase: return ""
        }
    }

    private func requestDeletion(_ entry: Daybook.Entry) {
        if let purchase = entry.purchase { perform(.remove(purchase)) }
        else { deletingPending = entry }
    }

    private func open(_ entry: Daybook.Entry) {
        switch entry {
        case .purchase(let purchase): perform(.sheet(.edit(purchase)))
        case .missing(let message, let part): perform(.sheet(.price(message, part, nil)))
        case .currency:
            if let currency = snapshot.currency { perform(.change(.confirm(currency))) }
            else { perform(.sheet(.currency)) }
        case .review(let message): perform(.page(.message(message.id)))
        }
    }

    private var emptyDay: some View {
        VStack(spacing: 10) {
            if snapshot.purchases.isEmpty && snapshot.pendingCount == 0 && selected == today {
                Text("Your first entry").font(.journal(.title2))
                Text("Type a purchase like “Tea 180” or tap + to enter the details.")
                    .font(.subheadline).foregroundStyle(Color.journalBody).multilineTextAlignment(.center)
                if canSuggest {
                    Button("Try “Tea 180”") { perform(.example("Tea 180")) }
                        .frame(minHeight: 44).accessibilityIdentifier("tryTea")
                }
            } else {
                Text("No expenses for this day.").foregroundStyle(Color.journalBody)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24)
    }
}

/// List does not publish scrollPosition like ScrollView. Track just the
/// row crossing the top edge so returning from search restores the journal.
private struct JournalListRow: ViewModifier {
    let id: String
    let keyboardUp: Bool
    let reachedTop: () -> Void

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!keyboardUp)
            .onGeometryChange(for: Bool.self) { geometry in
                let frame = geometry.frame(in: .named("journalList"))
                return frame.minY <= 0.5 && frame.maxY > 0.5
            } action: { atTop in
                if atTop { reachedTop() }
            }
            .id(id)
    }
}

/// Only the landscape and date strip handle horizontal day navigation.
/// Expense rows use the system list swipe behavior.
private struct DaySwipe: ViewModifier {
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalJournalPan(action: action))
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 28, coordinateSpace: .global)
                .onEnded { gesture in
                    let delta = gesture.translation
                    if abs(delta.width) >= 52 && abs(delta.width) > abs(delta.height) * 2 {
                        action(delta.width)
                    }
                })
        }
    }
}

@available(iOS 18.0, *)
private struct HorizontalJournalPan: UIGestureRecognizerRepresentable {
    let action: (CGFloat) -> Void

    // Reject vertical pans before recognition so the list can still scroll.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 2
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard pan.state == .ended else { return }
        let delta = pan.translation(in: pan.view)
        if abs(delta.x) >= 52 && abs(delta.x) > abs(delta.y) * 2 { action(delta.x) }
    }
}

extension LedgerCurrency {
    // Omit the fractional suffix on whole amounts. Keep full precision for cents,
    // the VoiceOver total, and the editable amount inside the sheet.
    func journalAmount(_ minor: Int64) -> String {
        guard (1...18).contains(scale) else { return formatted(minor) }
        let factor = (0..<scale).reduce(Int64(1)) { value, _ in value * 10 }
        return minor.isMultiple(of: factor) ? (minor / factor).formatted() : formatted(minor)
    }
}
