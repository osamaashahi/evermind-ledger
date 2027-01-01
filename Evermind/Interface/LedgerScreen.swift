import SwiftUI
import UIKit

enum JournalPage: Hashable {
    case day, all, pending, message(UUID)
}

enum JournalAction {
    case page(JournalPage), sheet(ConversationSheet), example(String), day(String), change(LedgerSession.Change)
    case delete(Daybook.Entry)
    case cyclePeriod, inspect(String, DaybookPeriod)
}

/// Keep the last visible entry on each screen while visiting another one.
/// Search has its own position so clearing it restores the full timeline.
struct JournalNavigation {
    fileprivate var positions: [JournalPage: Daybook.Position] = [:]
    fileprivate var day: String?
    var scope = Daybook.Scope()
    var matchPosition: Daybook.Position?

    func pastSummary(on selected: String) -> Bool {
        guard day == selected, let position = positions[.day] else { return false }
        return position.id != "summary"
    }
}

struct LedgerScreen: View {
    let ledger: LedgerSession
    let period: DaybookPeriod
    let index: Daybook
    @State private var editingPrice: UUID?
    let snapshot: LedgerSnapshot
    let entryCurrency: LedgerCurrency?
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
    @State private var searchResults: Daybook.Search?
    @State private var revealedEntry: String?

    // Rebuild the day index after a committed change, never on each keystroke.
    var body: some View {
        let matches = page == .all ? (searchResults ?? index.matching(navigation.scope)) : nil
        VStack(spacing: 0) {
            if page == .all {
                VStack(spacing: 6) {
                    timelineHeading
                    searchField
                    if !searching {
                        JournalFilters(filter: $navigation.scope.filter)
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, 6)
                .overlay { if focus.wrappedValue { dismissKeyboard } }
            }
            journalList(index, matches: matches)
        }
        .foregroundStyle(Color.daybookInk)
        .onChange(of: snapshot, initial: true) { _, new in
            searchResults = page == .all ? Daybook(new).matching(navigation.scope) : nil
        }
    }

    private func journalList(_ index: Daybook, matches: Daybook.Search?) -> some View {
        let filtered = matches != nil && !ItemName.key(navigation.scope.text).isEmpty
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
                revealedEntry = nil
            }, including: keyboardUp || revealedEntry != nil ? .all : .subviews)
            .onChange(of: keyboardUp) { revealedEntry = nil }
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
            .onChange(of: period) { _, _ in
                guard page == .day else { return }
                navigation.positions[.day] = Daybook.Position("summary")
                revealedEntry = nil
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                    proxy.scrollTo("summary", anchor: .top)
                }
            }
            .onChange(of: selected) {
                revealedEntry = nil
                if page == .day {
                    navigation.day = selected
                    navigation.positions[.day] = Daybook.Position("summary")
                    proxy.scrollTo("summary", anchor: .top)
                }
            }
            .onChange(of: navigation.scope) { _, scope in
                guard page == .all else { return }
                revealedEntry = nil
                searchResults = index.matching(scope)
                if !ItemName.key(scope.text).isEmpty {
                    navigation.matchPosition = Daybook.Position("matches")
                    proxy.scrollTo("matches", anchor: .top)
                } else if let saved = navigation.positions[.all], let days = searchResults?.days,
                          let id = saved.target(in: days) {
                    proxy.scrollTo(id, anchor: .top)
                } else {
                    proxy.scrollTo("matches", anchor: .top)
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
        let window = period.window(in: index, selected: selected)
        let day = window.summary
        VStack(spacing: 0) {
            summary(day, title: period == .daily ? stamp(selected, full: true) : period.title(for: window))
                .contentShape(Rectangle())
                .modifier(DaySwipe { delta in
                    guard !focus.wrappedValue,
                          let next = period.move(selected, by: delta < 0 ? 1 : -1, today: today) else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                        perform(.day(next))
                    }
                })
            Group {
                if period == .daily {
                    WeekdayStrip(selected: selected, today: today, activeDays: index.activeDays,
                                 label: { stamp($0, full: true) }) { day in
                        guard !focus.wrappedValue, !searching else { return }
                        perform(.day(day))
                    }
                } else {
                    PeriodCalendar(period: period, window: window, today: today, selected: selected, inspect: inspect)
                }
            }
            .id(period)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: period)
        .sensoryFeedback(.selection, trigger: period)
        .modifier(listRow("summary"))
        sectionHeading(day).buttonStyle(.plain).modifier(listRow("dayHeading"))
        if period == .daily {
            if day.entries.isEmpty { emptyDay.buttonStyle(.borderless).modifier(listRow("empty")) }
            else { rows(day, totals: day.totals) }
        } else if window.sections.isEmpty {
            Text("No expenses in this period.").foregroundStyle(Color.journalMuted)
                .padding(.vertical, 24).modifier(listRow("empty"))
        } else {
            ForEach(window.sections) { group in
                periodRow(group)
                    .modifier(listRow("subtotal-" + group.id))
            }
        }
        if day.pending == 0 && snapshot.pendingCount > 0 {
            Button("Pending · \(snapshot.pendingCount)") { perform(.page(.pending)) }
                .font(.subheadline).frame(minHeight: 44)
                .buttonStyle(.borderless).modifier(listRow("pending"))
        }
    }

    private func inspect(_ key: String) {
        if period == .yearly {
            // Keep the original day if we drill into its own month.
            let anchor = [selected, today].first { $0.prefix(7) == key.prefix(7) } ?? key
            perform(.inspect(anchor, .monthly))
        } else {
            perform(.inspect(key, .daily))
        }
    }

    private func periodRow(_ group: Daybook.Day) -> some View {
        let totals = group.totals
        let title = period == .yearly
            ? PurchaseDay.date(group.id)?.formatted(.dateTime.month(.wide)) ?? group.id
            : stamp(group.id)
        return Button { inspect(group.id) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.journal(.headline))
                    if group.pending > 0 {
                        Text("\(group.pending) pending").font(.caption).foregroundStyle(Color.journalPending)
                    }
                }
                JournalLeader()
                VStack(alignment: .trailing) {
                    if let totals {
                        if totals.isEmpty { Text("—") }
                        ForEach(totals.keys.sorted { $0.code < $1.code }, id: \.code) { currency in
                            Text(currency.code + " " + currency.journalAmount(totals[currency, default: 0]))
                                .font(.journal(.headline)).monospacedDigit()
                        }
                    } else { Text("Unavailable") }
                }
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.journalMuted)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(minHeight: 50).ledgerPanel().contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.bottom, 5)
        .accessibilityIdentifier("subtotal-\(group.id)")
    }

    @ViewBuilder private func timeline(_ index: Daybook, matches: Daybook.Search?) -> some View {
        let groups = page == .pending ? index.unfinished : matches?.days ?? index.days
        let searchingItems = page == .all && !ItemName.key(navigation.scope.text).isEmpty
        if page == .pending {
            timelineHeading.modifier(listRow("pendingHeading"))
            if !groups.isEmpty {
                Text("Pending entries stay out of spending until you finish them.")
                    .font(.footnote).foregroundStyle(Color.journalMuted)
                    .padding(.vertical, 8).modifier(listRow("pendingHelp"))
            }
        }
        if let matches {
            searchSummary(matches).modifier(listRow("matches", filtered: searchingItems))
        } else if groups.isEmpty {
            Text(page == .pending ? "All caught up." : "Your expenses will appear here.")
                .foregroundStyle(Color.journalBody).padding(.vertical, 24)
                .modifier(listRow("empty"))
        }
        ForEach(groups) { group in
            dateHeading(group).modifier(listRow(group.id, in: group, filtered: searchingItems))
            rows(group, totals: group.totals, filtered: searchingItems)
        }
    }

    private func summary(_ day: Daybook.Day, title: String) -> some View {
        let totals = day.totals
        let codes = totals?.keys.sorted { $0.code < $1.code } ?? []
        let compact = codes.count > 1 ||
            codes.contains { $0.journalAmount(totals?[$0] ?? 0).count > 8 }
        return VStack(alignment: .leading, spacing: 0) {
            Button { perform(.sheet(.dates)) } label: {
                HStack(spacing: 5) {
                    Text(title).contentTransition(reduceMotion ? .identity : .opacity)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.journalMeta(.caption))
                .textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 44)
                .shadow(color: .conversation, radius: 2)
            }
            .accessibilityIdentifier("chooseDate")
            Button { perform(.cyclePeriod) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if let totals {
                        if totals.isEmpty {
                            figure(0, currency: entryCurrency, compact: compact)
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
            .accessibilityValue(period.rawValue)
            .accessibilityHint("Switch to \(period.next.rawValue.lowercased()) view")
            let metaLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 7))
            metaLayout {
                Button { perform(.cyclePeriod) } label: {
                    HStack(spacing: 3) {
                        Text(period.rawValue).contentTransition(reduceMotion ? .identity : .opacity)
                        Image(systemName: "arrow.triangle.2.circlepath").font(.caption2)
                    }
                    .font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("currentPeriod")
                .accessibilityHint("Change the period")
                if !typeSize.isAccessibilitySize { Text("·").foregroundStyle(Color.journalBody) }
                Text(day.entries.count == 1 ? "1 entry" : "\(day.entries.count) entries")
                    .foregroundStyle(Color.journalBody)
                if day.pending > 0 {
                    if !typeSize.isAccessibilitySize { Text("·").foregroundStyle(Color.journalBody) }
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
            .shadow(color: .conversation, radius: 2)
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
        if totals.isEmpty { return entryCurrency.map { "\($0.code) \($0.formatted(0))" } ?? "0" }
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

    private func stamp(_ key: String, full: Bool = false) -> String {
        guard let date = PurchaseDay.date(key) else { return key }
        let style = Date.FormatStyle().weekday(full ? .wide : .abbreviated).month(.abbreviated).day()
        return key.prefix(4) == today.prefix(4) ? date.formatted(style) : date.formatted(style.year())
    }

    private func sectionHeading(_ day: Daybook.Day) -> some View {
        HStack {
            let heading = period == .daily ? (day.id == today ? "Today" : stamp(day.id))
                : (period == .yearly ? "By month" : "By day")
            Text(heading).font(.journal(.title2)).contentTransition(reduceMotion ? .identity : .opacity)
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
            if page == .pending {
                Text("All dates").ledgerSectionLabel()
            } else if searching {
                Button("Done") { searching = false }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
            } else if page == .all {
                Button("Choose items") { perform(.sheet(.items)) }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("chooseItems")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.journalMuted)
                .accessibilityHidden(true)
            TextField("Search by item, shop or variety", text: $navigation.scope.text)
                .focused(searchFocus)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search).onSubmit { searching = false }
                .frame(minHeight: 44).accessibilityIdentifier("expenseSearch")
            if !navigation.scope.text.isEmpty {
                Button { navigation.scope.text = "" } label: {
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
                        Text(matches.includesPartialMatches ? "Including partial matches" : "\(matches.purchases.count) paid")
                            .ledgerSectionLabel()
                        ForEach(totals.keys.sorted { $0.code < $1.code }, id: \.code) { currency in
                            Text(currency.code + " " + currency.formatted(totals[currency, default: 0]))
                                .font(.journal(.title)).monospacedDigit()
                                .accessibilityIdentifier("searchTotal-\(currency.code)")
                        }
                    }
                } else {
                    Text("Total unavailable").font(.headline)
                }
                if !navigation.scope.text.isEmpty,
                   let purchase = matches.purchases.first(where: {
                       $0.unitPrice != nil && ItemName.identity($0.item) == ItemName.identity(navigation.scope.text)
                   }) {
                    Button("Price history for " + [purchase.item, purchase.variety].compactMap { $0 }.joined(separator: " · ")) {
                        perform(.sheet(.history(purchase)))
                    }
                    .buttonStyle(.borderless).font(.subheadline)
                    .accessibilityIdentifier("searchPriceHistory")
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
        Button { perform(.inspect(group.id, .daily)) } label: {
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
            if page == .pending, case .missing(let message, let part) = entry, editingPrice == part.id,
               let currency = message.currency {
                let next = nextPending(after: part.id)
                InlinePrice(ledger: ledger, part: part, currency: currency, metadata: metadata(entry),
                            hasNext: next != nil, complete: { editingPrice = $0 ? next : nil },
                            details: { amount, format in
                                let number = amount.isEmpty ? nil : ChatInput(text: amount, day: entry.day, format: format, currency: currency)
                                perform(.sheet(.price(message, part, number)))
                            })
                    .id(part.id)
                    .modifier(listRow(entry.id, in: day, filtered: filtered))
            } else {
                rowButton(entry, multipleCurrencies: (totals?.count ?? 2) > 1)
                    // Keep the group outline, separators and highlight stationary.
                    .modifier(JournalDeleteSwipe(id: entry.id, revealed: $revealedEntry,
                                                 pending: entry.isPending, delete: { delete(entry) }))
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
            }
        }
    }

    private func nextPending(after id: UUID) -> UUID? {
        let ids = self.index.unfinished.flatMap(\.entries).compactMap { entry -> UUID? in
            guard case .missing(let message, let part) = entry, message.currency != nil else { return nil }
            return part.id
        }
        guard ids.count > 1, let index = ids.firstIndex(of: id) else { return nil }
        return ids[(index + 1) % ids.count]
    }

    private func rowButton(_ entry: Daybook.Entry, multipleCurrencies: Bool) -> some View {
        // Capture the state before the list's simultaneous tap closes Delete.
        let closing = revealedEntry != nil
        return Button {
            if closing { revealedEntry = nil } else { open(entry) }
        } label: {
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
            delete(entry)
        }
        .accessibilityIdentifier(entry.isPending ? "deletePending" : "deleteExpense")
    }

    private func delete(_ entry: Daybook.Entry) {
        revealedEntry = nil
        // A VoiceOver action can bypass the list's touch hit-testing gate.
        guard !focus.wrappedValue, !searching else {
            focus.wrappedValue = false
            searching = false
            return
        }
        perform(.delete(entry))
    }

    @ViewBuilder private func rowContent(_ entry: Daybook.Entry, multipleCurrencies: Bool) -> some View {
        let name = Text(verbatim: entry.item).font(.callout.weight(.medium))
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
        let info = metadata(entry)
        let note = Text(verbatim: info).font(.caption).foregroundStyle(Color.journalMuted)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        if case .purchase(let purchase) = entry {
            let value = multipleCurrencies ? purchase.price : purchase.currency.journalAmount(purchase.amountMinor)
            let price = Text(verbatim: value).font(.journal(.headline)).monospacedDigit()
                .accessibilityLabel(Text(verbatim: purchase.price))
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
        var parts = [localizedQuantity(entry.quantity), entry.variety ?? "", entry.shop ?? ""].filter { !$0.isEmpty }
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

    private func open(_ entry: Daybook.Entry) {
        switch entry {
        case .purchase(let purchase): perform(.sheet(.edit(purchase)))
        case .missing(let message, let part):
            if page == .pending, message.currency != nil { editingPrice = part.id }
            else { perform(.sheet(.price(message, part, nil))) }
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

private struct InlinePrice: View {
    let ledger: LedgerSession
    let part: ChatPart
    let currency: LedgerCurrency
    let metadata: String
    let hasNext: Bool
    let complete: (Bool) -> Void
    let details: (String, AmountFormat) -> Void
    @State private var amount = ""
    @State private var format = AmountFormat()
    @State private var operation = UUID()
    @State private var saving = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: part.item).font(.journal(.title2))
                Spacer()
                Button { complete(false) } label: { Image(systemName: "chevron.up") }
                    .accessibilityLabel("Collapse")
            }
            Text(verbatim: metadata).font(.footnote).foregroundStyle(Color.journalMuted)
            HStack {
                TextField("Amount", text: $amount)
                    .keyboardType(.decimalPad).focused($focused)
                    .accessibilityLabel("Price for \(part.item)").accessibilityIdentifier("priceInput")
                    .onChange(of: amount) { _, _ in operation = UUID(); errorMessage = nil }
                Text(currency.code).font(.journalMeta(.caption))
            }.ledgerInput(focused: focused)
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(Color.accentColor) }
            Button("Save price") { save(advance: false) }
                .buttonStyle(LedgerButtonStyle()).disabled(amount.isEmpty)
                .accessibilityIdentifier("savePrice")
            HStack {
                Button("Edit details") { focused = false; details(amount, format) }
                Spacer()
                if hasNext {
                    Button("Save & next") { save(advance: true) }
                        .disabled(amount.isEmpty).accessibilityIdentifier("saveNextPrice")
                }
            }.font(.subheadline).frame(minHeight: 44)
        }
        .buttonStyle(.borderless).padding(14).ledgerPanel()
        .disabled(saving || ledger.isBusy)
        .task { focused = true }
    }

    private func save(advance: Bool) {
        guard !saving, !ledger.isBusy else { return }
        let reply = PriceReply(id: operation, part: part, amount: amount, format: format)
        saving = true
        Task {
            defer { saving = false }
            do {
                _ = try format.minorUnits(reply.amount, currency: currency)
                try await ledger.apply(.price(reply))
                complete(advance)
            } catch {
                errorMessage = error.localizedDescription
                focused = true
            }
        }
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

/// Drag the weekdays directly, independently of the landscape's page swipe.
private struct WeekdayStrip: View {
    let selected: String
    let today: String
    let activeDays: Set<String>
    let label: (String) -> String
    let select: (String) -> Void

    @Environment(\.layoutDirection) private var direction
    @State private var dial = WeekdayDial()
    @State private var tick = 0
    @GestureState private var dragging = false
    @State private var horizontal: Bool?

    var body: some View {
        interactiveStrip
            .sensoryFeedback(.selection, trigger: tick)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("weekdayDial")
    }

    @ViewBuilder private var interactiveStrip: some View {
        if #available(iOS 18.0, *) {
            buttons.gesture(HorizontalJournalPan { pan in
                switch pan.state {
                case .began, .changed, .ended:
                    scrub(pan.translation(in: pan.view).x, began: pan.state == .began)
                default: break
                }
            })
        } else {
            // Share the iOS 17 list's vertical drag. Lock axis once per touch.
            buttons.simultaneousGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { value in
                    let first = horizontal == nil
                    let delta = value.translation
                    if first { horizontal = abs(delta.width) > abs(delta.height) * 2 }
                    if horizontal == true { scrub(delta.width, began: first) }
                }
                .onEnded { value in
                    if horizontal == true { scrub(value.translation.width, began: false) }
                    horizontal = nil
                })
                .onChange(of: dragging) { if !dragging { horizontal = nil } }
        }
    }

    private func scrub(_ x: CGFloat, began: Bool) {
        var updated = dial
        if began { updated.begin(selected: selected, today: today) }
        let translation = Double(direction == .rightToLeft ? -x : x)
        guard let next = updated.scrub(translation: translation, today: today) else {
            if updated != dial { dial = updated }
            return
        }
        // Display the latest amount and rows together. Do not queue numeric
        // transitions or a second day change on release.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dial = updated
            tick &+= 1
            select(next)
        }
    }

    private var buttons: some View {
        HStack(spacing: 3) {
            ForEach(dial.days(selected: selected, today: today), id: \.self) { key in
                if let date = PurchaseDay.date(key) {
                    let active = selected == key
                    Button { if !dragging { select(key) } } label: {
                        VStack(spacing: 1) {
                            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.journalMeta(.caption2)).textCase(.uppercase).tracking(0.5)
                                .foregroundStyle(active ? Color.journalOnAction : Color.journalMuted)
                            Text(date.formatted(.dateTime.day())).font(.journal(.callout)).monospacedDigit()
                            Circle().fill(active ? Color.journalAccent : Color.journalMuted)
                                .frame(width: 3, height: 3)
                                .opacity(activeDays.contains(key) ? 1 : 0)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(active ? Color.journalOnAction : Color.daybookInk)
                        .background(active ? Color.journalAction : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(key))
                    .accessibilityValue(activeDays.contains(key) ? "Has entries" : "No entries")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("day-\(key)")
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Color.journalRule.frame(height: 1) }
        .overlay(alignment: .bottom) { Color.journalRule.frame(height: 1) }
        .contentShape(Rectangle())
    }
}

/// The landscape pages one day on release. The strip handles its own pan.
private struct DaySwipe: ViewModifier {
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalJournalPan { pan in
                guard pan.state == .ended else { return }
                let delta = pan.translation(in: pan.view)
                if abs(delta.x) >= 52 && abs(delta.x) > abs(delta.y) * 2 { action(delta.x) }
            })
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
    let action: (UIPanGestureRecognizer) -> Void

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
        action(pan)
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
