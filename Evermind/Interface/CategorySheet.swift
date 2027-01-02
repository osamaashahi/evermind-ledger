import SwiftUI

/// Inspect the current period without replacing the Daybook's visible rows.
struct CategorySheet: View {
    let day: Daybook.Day
    let title: String
    let selected: String
    let today: String
    let present: (ConversationSheet) -> Void

    @State private var expanded: JournalCategory.ID?
    @State private var detent = PresentationDetent.medium
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            DaybookSheetTitle(title: "By category")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    if let groups = JournalCategory.groups(in: day) {
                        let mixed = Set(groups.map { $0.id.currency }).count > 1
                        if groups.isEmpty {
                            Text(day.pending > 0 ? "No confirmed spending yet." : "No expenses in this period.")
                                .font(.subheadline).foregroundStyle(Color.journalMuted).padding(.vertical, 20)
                        }
                        ForEach(groups) { group in
                            let open = expanded == group.id
                            CategoryHeading(group: group, open: open, showCurrency: mixed) {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                                    expanded = open ? nil : group.id
                                    if !open { detent = .large }
                                }
                            }
                            if open { purchases(in: group) }
                        }
                    } else {
                        Text("Total unavailable")
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.horizontal, 22).padding(.top, 20)
        .foregroundStyle(Color.daybookInk)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(25)
    }

    private var summary: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            Text(title).font(.journalMeta(.caption)).textCase(.uppercase)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let totals = day.totals {
                VStack(alignment: .trailing) {
                    ForEach(totals.keys.sorted { $0.code < $1.code }, id: \.code) { currency in
                        Text(verbatim: currency.code + " " + currency.journalAmount(totals[currency, default: 0]))
                            .font(.journal(.headline)).monospacedDigit()
                    }
                }
            }
        }
        .padding(.bottom, 14)
    }

    @ViewBuilder private func purchases(in group: JournalCategory) -> some View {
        let key = group.id
        let name = key.category.title
        let month = SpendingTrends.monthIndex(for: selected, today: today)
        Button {
            present(.trends(.category(key.category), key.currency, month ?? 5))
        } label: {
            HStack {
                Text(month == nil ? "See recent \(name) in Trends" : "See \(name) in Trends")
                Image(systemName: "chevron.right").font(.caption2)
            }.font(.footnote).padding(.leading, 37).frame(minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("categoryTrends")
        LazyVStack(spacing: 0) {
            ForEach(group.purchases) { purchase in
                Button { present(.edit(purchase)) } label: {
                    HStack {
                        Text(verbatim: purchase.itemWithVariety).font(.subheadline)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 2)
                        Text(verbatim: dayLabel(purchase.paidDay, today: today))
                            .font(.caption).foregroundStyle(Color.journalMuted)
                        Text(verbatim: key.currency.journalAmount(purchase.amountMinor))
                            .font(.journal(.subheadline)).monospacedDigit()
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .overlay(alignment: .top) { Color.journalRuleSoft.frame(height: 0.5) }
                    .padding(.leading, 37)
                }.buttonStyle(.plain)
            }
        }
    }
}
