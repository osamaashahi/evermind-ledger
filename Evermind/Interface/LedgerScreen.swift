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

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 49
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
                    Divider().padding(.top, 11)
                    sectionHeading(day)
                    if day.entries.isEmpty { emptyDay }
                    rows(day, totals: day.totals)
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
                            .foregroundStyle(.secondary).padding(.vertical, 24)
                    }
                    ForEach(groups) { group in
                        dateHeading(group)
                        rows(group, totals: group.totals)
                    }
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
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
        let long = codes.count > 1 || typeSize.isAccessibilitySize ||
            codes.contains { $0.journalAmount(totals?[$0] ?? 0).count > 8 }
        return VStack(alignment: .leading, spacing: 0) {
            Button { perform(.sheet(.dates)) } label: {
                HStack(spacing: 5) {
                    Text(stamp(selected, full: true))
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(minHeight: 37)
            }
            .accessibilityIdentifier("chooseDate")
            Button { perform(.sheet(.spending)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if let totals {
                        if totals.isEmpty {
                            figure(0, currency: snapshot.currency, compact: long)
                        } else {
                            ForEach(codes, id: \.code) { currency in
                                figure(totals[currency, default: 0], currency: currency, compact: long)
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
                    .foregroundStyle(.secondary)
                if day.pending > 0 {
                    Text("·").foregroundStyle(.secondary)
                    Button("\(day.pending) pending") { perform(.page(.pending)) }
                        .foregroundStyle(scheme == .dark ? Color.orange : Color(red: 0.63, green: 0.3, blue: 0))
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("pendingCount")
                }
            }
            .font(.footnote)
            .frame(minHeight: 40)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 157, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Image(scheme == .dark ? "Moonlight" : "Alpine")
                .resizable()
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                    .init(color: .black, location: 0.85), .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0.20),
                    .init(color: .black.opacity(0.08), location: 0.40),
                    .init(color: .black, location: 0.60)
                ], startPoint: .leading, endPoint: .trailing))
                .opacity(long ? 0.25 : 1)
                .padding(.horizontal, -22)
                .accessibilityHidden(true).allowsHitTesting(false)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: currency?.journalAmount(amount) ?? "0")
                .font(.system(size: min(amountSize, compact ? 34 : 54), weight: .semibold))
                .tracking(-1.7)
                .minimumScaleFactor(0.5).lineLimit(1)
                .accessibilityIdentifier("todayAmount")
            if let currency {
                Text(currency.code).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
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
                        VStack(spacing: 4) {
                            Text(date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "en"))))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(active ? Color.white : Color.secondary)
                            Text(date.formatted(.dateTime.day())).font(.callout.weight(.semibold))
                            Circle().frame(width: 4, height: 4).opacity(index.activeDays.contains(key) ? 0.45 : 0)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .foregroundStyle(active ? Color.white : Color.daybookInk)
                        .background(active ? Color.actionBlue : Color.clear, in: RoundedRectangle(cornerRadius: 14))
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
        .padding(.top, 8)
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
            .accessibilityIdentifier(day.id == today ? "allEntries" : "returnToday")
        }
        .padding(.top, 10)
    }

    private var timelineHeading: some View {
        HStack {
            Text(page == .pending ? "Pending" : "All entries").font(.journal(.title))
            Spacer()
            if page == .all {
                Button("Filter") { perform(.sheet(.allSpending)) }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("showSpending")
            }
        }
    }

    private func dateHeading(_ group: Daybook.Day) -> some View {
        Button { perform(.day(group.id)) } label: {
            HStack {
                Text(group.id == today ? "Today" : stamp(group.id)).font(.journal(.headline))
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
        }
    }

    private func rows(_ day: Daybook.Day, totals: [LedgerCurrency: Int64]?) -> some View {
        ForEach(day.entries) { entry in
            Button { open(entry) } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: entry.item).font(.body.weight(.medium)).lineLimit(3)
                        let info = metadata(entry)
                        if !info.isEmpty {
                            Text(verbatim: info).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if case .purchase(let purchase) = entry {
                        let multi = (totals?.count ?? 2) > 1
                        Text(verbatim: multi ? purchase.price : purchase.currency.journalAmount(purchase.amountMinor))
                            .font(.body.weight(.semibold)).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.7).layoutPriority(1)
                    } else {
                        Text(actionLabel(entry)).font(.caption.weight(.semibold))
                            .foregroundStyle(scheme == .dark ? Color.orange : Color(red: 0.63, green: 0.3, blue: 0))
                            .padding(9).background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
                    }
                }
                .padding(.vertical, 8).frame(minHeight: 66)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).multilineTextAlignment(.leading)
            .accessibilityIdentifier(identifier(entry))
            .contextMenu {
                if entry.isPending {
                    Button("Discard pending entry", role: .destructive) { removal = entry }
                }
            }
            if day.entries.last?.id != entry.id { Divider() }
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
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if canSuggest {
                    Button("Try “Tea 180”") { perform(.example("Tea 180")) }
                        .frame(minHeight: 44).accessibilityIdentifier("tryTea")
                }
            } else {
                Text("No expenses for this day.").foregroundStyle(.secondary)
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
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
            }
            .font(.footnote.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .multilineTextAlignment(.center)
        }.padding(.top, 12)
    }
}

private extension LedgerCurrency {
    // Omit the fractional suffix on whole amounts. Keep full precision for cents,
    // the VoiceOver total, and the editable amount inside the sheet.
    func journalAmount(_ minor: Int64) -> String {
        guard (1...18).contains(scale) else { return formatted(minor) }
        let factor = (0..<scale).reduce(Int64(1)) { value, _ in value * 10 }
        return minor.isMultiple(of: factor) ? (minor / factor).formatted() : formatted(minor)
    }
}
