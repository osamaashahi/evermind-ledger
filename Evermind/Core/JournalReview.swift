import Foundation

/// A category's share always has a single currency and the same denominator as the header.
struct JournalCategory: Identifiable {
    struct ID: Hashable {
        let category: ExpenseCategory
        let currency: LedgerCurrency
    }
    let id: ID
    let purchases: [Purchase]
    let amount: Int64
    let total: Int64

    var share: String {
        guard total > 0 else { return "—" }
        if amount == total { return "100%" }
        let value = Int((100 * Double(amount) / Double(total)).rounded())
        if value == 0 && amount > 0 { return "<1%" }
        return value == 100 ? ">99%" : "\(value)%"
    }

    struct Slice: Identifiable {
        let group: JournalCategory
        let start: Double
        let end: Double
        var id: JournalCategory.ID { group.id }
    }

    /// Build a separate clockwise scale for each currency. Derive endpoints
    /// from cumulative minor units so rounded labels never size the segments.
    static func rings(for groups: [Self]) -> [LedgerCurrency: [Slice]] {
        Dictionary(grouping: groups, by: \.id.currency).mapValues { rows in
            var running: Int64 = 0
            return rows.compactMap { row in
                guard row.total > 0, row.amount > 0 else { return nil }
                let start = Double(running) / Double(row.total)
                running += row.amount
                return Slice(group: row, start: start, end: Double(running) / Double(row.total))
            }
        }
    }

    static func groups(in day: Daybook.Day) -> [Self]? {
        guard let totals = day.totals else { return nil }
        let groups = Dictionary(grouping: day.entries.compactMap(\.purchase)) {
            ID(category: $0.category, currency: $0.currency)
        }
        return groups.map { key, purchases in
            // The checked per-currency sum above bounds every positive subset.
            Self(id: key, purchases: purchases, amount: purchases.reduce(0) { $0 + $1.amountMinor },
                 total: totals[key.currency, default: 0])
        }.sorted {
            if $0.id.currency.code != $1.id.currency.code { return $0.id.currency.code < $1.id.currency.code }
            if $0.amount != $1.amount { return $0.amount > $1.amount }
            return $0.id.category.title < $1.id.category.title
        }
    }
}

/// Logical points relative to the center of the Daybook chart. The ring and
/// its hit targets use the same angles, even for tiny, rounded shares.
struct CategoryRingLayout {
    // The engraving extends 86 units from the center to each compass tip.
    static let diameter: CGFloat = 132
    static let plateScale = diameter / 172
    static let pinRadius = 65 * plateScale

    struct Segment: Identifiable {
        let slice: JournalCategory.Slice
        let direction: CGPoint
        var labelY: CGFloat = 0
        var id: JournalCategory.ID { slice.id }
        var side: CGFloat { direction.x < 0 ? -1 : 1 }
        var whole: Bool { slice.start == 0 && slice.end == 1 }

        func offset(_ lift: CGFloat) -> CGPoint {
            let distance: CGFloat = whole ? 0 : lift * 7 * CategoryRingLayout.plateScale
            return CGPoint(x: direction.x * distance, y: direction.y * distance)
        }

        func scale(_ lift: CGFloat) -> CGFloat { whole ? 1 + 0.055 * lift : 1 }

        func contains(_ point: CGPoint, lifted: Bool) -> Bool {
            let shift = offset(lifted ? 1 : 0)
            let x = point.x - shift.x, y = point.y - shift.y
            // Keep the tap band 44 points wide independently of the engraved stroke.
            let radius = 64 * CategoryRingLayout.plateScale * scale(lifted ? 1 : 0)
            guard abs(hypot(x, y) - radius) <= 22 else { return false }
            let angle = Double(atan2(x, -y)) / (2 * .pi)
            let fraction = angle < 0 ? angle + 1 : angle
            return fraction >= slice.start && fraction < slice.end
        }
    }

    let segments: [Segment]
    let height: CGFloat

    init(_ slices: [JournalCategory.Slice]) {
        var items = slices.map { slice in
            let angle = CGFloat((slice.start + slice.end) * .pi)
            return Segment(slice: slice, direction: CGPoint(x: sin(angle), y: -cos(angle)))
        }
        // Keep labels in angular order on each side. Reserve room for all
        // remaining labels before placing one, so crowded periods grow taller.
        let sides = Dictionary(grouping: items.indices) { items[$0].side }
        let spacing: CGFloat = 48
        height = max(Self.diameter + 42, CGFloat(sides.values.map(\.count).max() ?? 0) * spacing + 8)
        for indices in sides.values {
            let ordered = indices.sorted { items[$0].direction.y < items[$1].direction.y }
            var top = -height / 2 + 23
            for (rank, index) in ordered.enumerated() {
                let bottom = height / 2 - 23 - CGFloat(ordered.count - rank - 1) * spacing
                let ideal = items[index].direction.y * Self.pinRadius * 1.41
                items[index].labelY = min(bottom, max(top, ideal))
                top = items[index].labelY + spacing
            }
        }
        segments = items
    }

    func hit(at point: CGPoint, expanded: JournalCategory.ID?) -> JournalCategory.ID? {
        if let lifted = segments.first(where: { $0.id == expanded }), lifted.contains(point, lifted: true) {
            return lifted.id
        }
        return segments.first { $0.id != expanded && $0.contains(point, lifted: false) }?.id
    }
}

extension SpendingTrends {
    /// Highlight a substantial unmatched payment while keeping it in the totals.
    var reviewPurchase: Purchase? {
        guard scope == .all, current.pending == 0, previous.pending == 0,
              let delta, delta > 0, current.purchases.count > 1 else { return nil }
        let prior = Set(previous.purchases.map { TrendScope.item($0.category, $0.item, $0.variety).id })
        return current.purchases.filter {
            $0.amountMinor >= delta / 3 + (delta % 3 == 0 ? 0 : 1)
                && !prior.contains(TrendScope.item($0.category, $0.item, $0.variety).id)
        }.max { $0.amountMinor < $1.amountMinor }
    }

    struct PacePoint: Identifiable {
        let id: Int
        let day: String
        let current: Int64
        let previous: Int64
    }

    var pace: [PacePoint] {
        guard scope == .all, selected.isPartial, let cutoff = paceCutoff,
              current.purchases.contains(where: { $0.paidDay <= cutoff.current }),
              previous.purchases.contains(where: { $0.paidDay <= cutoff.previous }) else { return [] }
        // A week has seven daily observations. A year has twelve monthly ones.
        func keys(_ period: TrendPeriod, through: String) -> [String] {
            if period.interval == .yearly {
                let count = Int(through.dropFirst(5).prefix(2)) ?? 0
                return (0..<count).map { String(period.start.prefix(5)) + String(format: "%02d", $0 + 1) }
            }
            let limit = period.interval == .weekly ? 7 : 31
            return (0..<limit).compactMap { step in
                guard let day = PurchaseDay.offset(period.start, by: step), day <= through else { return nil }
                return day
            }
        }
        let dates = keys(current, through: cutoff.current), prior = keys(previous, through: cutoff.previous)
        guard dates.count > 1, dates.count == prior.count else { return [] }
        func running(_ period: TrendPeriod, through: String, _ keys: [String]) -> [Int64] {
            let length = period.interval == .yearly ? 7 : 10
            var paid: [String: Int64] = [:]
            for purchase in period.purchases where purchase.paidDay <= through {
                paid[String(purchase.paidDay.prefix(length)), default: 0] += purchase.amountMinor
            }
            var total: Int64 = 0
            return keys.map { total += paid[$0, default: 0]; return total }
        }
        let a = running(current, through: cutoff.current, dates)
        let b = running(previous, through: cutoff.previous, prior)
        return dates.indices.map { i in
            let date: String
            if current.interval == .yearly {
                // The point includes the full month, up to the comparison cutoff.
                date = i == dates.count - 1 ? cutoff.current :
                    PurchaseDay.offset(dates[i + 1] + "-01", by: -1) ?? current.end
            } else {
                date = dates[i]
            }
            return PacePoint(id: i + 1, day: date, current: a[i], previous: b[i])
        }
    }

    static func monthIndex(for day: String, today: String) -> Int? {
        guard let from = PurchaseDay.date(String(day.prefix(7)) + "-01", zone: .gmt),
              let to = PurchaseDay.date(String(today.prefix(7)) + "-01", zone: .gmt) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let distance = calendar.dateComponents([.month], from: from, to: to).month,
              (0..<6).contains(distance) else { return nil }
        return 5 - distance
    }
}
