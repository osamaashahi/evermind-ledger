import SwiftUI

/// Same vector plates as the canvas, tinted using the journal's ink.
struct JournalEtching: View {
    let category: ExpenseCategory
    var item: String? = nil
    var size: CGFloat = 27

    private var asset: String {
        if let item, category == .groceries {
            let key = ItemName.key(item)
            if ["milk", "bread", "rice", "eggs"].contains(key) { return key }
        }
        return category.rawValue
    }

    var body: some View {
        Image("Etching-" + asset)
            .renderingMode(.template)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CategoryHeading: View {
    let group: JournalCategory
    let open: Bool
    let showCurrency: Bool
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let key = group.id
        let code = key.currency
        let amount = (showCurrency ? code.code + " " : "") + code.journalAmount(group.amount)
        let layout = typeSize.isAccessibilitySize || amount.count > 10
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 7))
        return Button(action: toggle) {
            HStack(spacing: 10) {
                JournalEtching(category: key.category)
                    .foregroundStyle(open ? Color.accentColor : Color.journalBody)
                layout {
                    HStack(spacing: 7) {
                        Text(key.category.title).font(.journal(.body))
                            .foregroundStyle(open ? Color.accentColor : Color.daybookInk)
                        Text(group.share).font(.journalItalic(.footnote)).foregroundStyle(Color.journalMuted)
                        JournalLeader()
                    }
                    Text(verbatim: amount).monospacedDigit().font(.journal(.headline))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.caption2).foregroundStyle(Color.journalMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 55).padding(.vertical, 1)
            .overlay(alignment: .top) { Color.journalRule.frame(height: 0.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("category-\(code.code)-\(key.category.rawValue)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }
}
