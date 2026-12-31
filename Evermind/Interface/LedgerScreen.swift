import SwiftUI

enum JournalPage: Hashable {
    case day, all, pending, message(UUID), chat
}

enum JournalAction {
    case page(JournalPage), sheet(ConversationSheet), example(String), day(String), change(LedgerSession.Change)
}

struct LedgerScreen: View {
    let snapshot: LedgerSnapshot
    let page: JournalPage
    let today: String
    let selected: String
    let canSuggest: Bool
    let perform: (JournalAction) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 57
    @State private var book: Daybook?
    @State private var removal: Daybook.Entry?

    // Rebuild the day index after a committed change, never on each keystroke.
    var body: some View {
        let index = book ?? Daybook(snapshot)
        let day = index.day(selected)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if page == .day {
                    summary(day)
                    strip(index)
                    sectionHeading(day)
                    if day.entries.isEmpty { emptyDay }
                    else { rows(day, totals: day.totals) }
                    if canSuggest && !day.entries.isEmpty && selected == today { suggestion }
                    if day.pending == 0 && snapshot.pendingCount > 0 {
                        Button("Unfinished entries · \(snapshot.pendingCount)") { perform(.page(.pending)) }
                            .font(.subheadline).frame(minHeight: 44)
                    }
                } else {
                    let groups = page == .pending ? index.unfinished : index.days
                    timelineHeading
                    if groups.isEmpty {
                        Text(page == .pending ? "All caught up." : "Your expenses will appear here.")
                            .foregroundStyle(Color.journalBody).padding(.vertical, 24)
                    }
                    ForEach(groups) { group in
                        dateHeading(group)
                        rows(group, totals: group.totals)
                    }
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
            .foregroundStyle(Color.daybookInk)
        }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Discard this pending entry?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), titleVisibility: .visible, presenting: removal) { entry in
            Button("Discard entry", role: .destructive) { discard(entry) }
        } message: { entry in
            Text(verbatim: entry.item + " will leave Pending. Your spending will stay the same.")
        }
        .onChange(of: snapshot, initial: true) { _, new in book = Daybook(new) }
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
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0.23),
                    .init(color: .black, location: 0.58)
                ], startPoint: .leading, endPoint: .trailing))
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
        .padding(.vertical, 9)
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
                    Text(day.id == today ? "All entries" : "Today")
                    Image(systemName: "chevron.right").font(.caption2)
                }.font(.footnote.weight(.medium)).frame(minHeight: 44)
            }
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier(day.id == today ? "allEntries" : "returnToday")
        }
        .padding(.top, 8).padding(.bottom, 5)
    }

    private var timelineHeading: some View {
        HStack {
            Text(page == .pending ? "Pending" : "All entries").font(.journal(.title))
            Spacer()
            if page == .all {
                Button("Filter") { perform(.sheet(.allSpending)) }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("showSpending")
            }
        }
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
            .frame(minHeight: 44).padding(.top, 10)
        }.buttonStyle(.plain)
    }

    private func rows(_ day: Daybook.Day, totals: [LedgerCurrency: Int64]?) -> some View {
        let panel = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return LazyVStack(spacing: 0) {
            ForEach(day.entries) { entry in
                Button { open(entry) } label: {
                    rowContent(entry, multipleCurrencies: (totals?.count ?? 2) > 1)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).multilineTextAlignment(.leading)
                .accessibilityIdentifier(identifier(entry))
                .contextMenu {
                    if entry.isPending {
                        Button("Discard pending entry", role: .destructive) { removal = entry }
                    }
                }
                if day.entries.last?.id != entry.id { Color.journalRuleSoft.frame(height: 1) }
            }
        }
        .background(Color.paper, in: panel)
        .overlay { panel.strokeBorder(Color.journalRule).allowsHitTesting(false) }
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
        if case .purchase(let p) = entry, snapshot.editHistory[p.id]?.isEmpty == false { parts.append("Edited") }
        return parts.joined(separator: " · ")
    }

    private func actionLabel(_ entry: Daybook.Entry) -> String {
        switch entry {
        case .currency: return snapshot.currency == nil ? "Currency" : "Retry"
        case .missing: return "Add price"
        case .review: return "Review"
        case .purchase: return ""
        }
    }

    private func discard(_ entry: Daybook.Entry) {
        switch entry {
        case .currency(let draft): perform(.change(.discard(draft.id)))
        case .missing(_, let part): perform(.change(.discardCard(part)))
        case .review(let message): perform(.change(.discardChat(message.id)))
        case .purchase: break
        }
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
                Text("Type what you bought and how much you paid, or tap + to enter the details.")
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

    private var suggestion: some View {
        let last = snapshot.purchases.first { $0.quantity != nil } ?? snapshot.purchases.first
        let question = last.map { "How much did I pay for \($0.item) last time?" } ?? ConversationWelcome.todayQuestion
        return Button { perform(.example(question)) } label: {
            HStack(spacing: 7) {
                Text(verbatim: question)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .font(.journalItalic(.subheadline))
            .foregroundStyle(Color.journalBody)
            .frame(maxWidth: .infinity, minHeight: 44)
            .multilineTextAlignment(.center)
        }.padding(.top, 12)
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
