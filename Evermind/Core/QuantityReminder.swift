import Foundation

/// A reminder can supply a tappable example but can never fill a receipt.
/// Read current records only, so clearing a quantity or deleting a purchase
/// also removes it from these suggestions.
struct QuantityReminder: Identifiable, Equatable, Sendable {
    let id: Int
    let entry: ChatEntry
    let previous: String?

    static func missing(in entries: [ChatEntry], snapshot: LedgerSnapshot) -> [Self] {
        let needed = entries.indices.filter { entries[$0].quantity == nil }
        guard !needed.isEmpty else { return [] }
        let names = Set(needed.map { ItemName.identity(entries[$0].item) })
        let history = snapshot.purchases.filter { $0.quantity != nil && names.contains(ItemName.identity($0.item)) }
        guard !history.isEmpty else { return [] }
        let grouped = Dictionary(grouping: history) { ItemName.identity($0.item) }
        return needed.compactMap { index in
            let entry = entries[index]
            guard let matches = grouped[ItemName.identity(entry.item)] else { return nil }
            let previous = lastQuantity(for: entry.item, variety: entry.variety, in: matches, snapshot: snapshot)
            return Self(id: index, entry: entry, previous: previous)
        }
    }

    static func lastQuantity(for item: String, variety: String?, in snapshot: LedgerSnapshot?) -> String? {
        guard let snapshot, !item.isEmpty else { return nil }
        let name = ItemName.identity(item)
        let rows = snapshot.purchases.filter { $0.quantity != nil && ItemName.identity($0.item) == name }
        return lastQuantity(for: item, variety: variety, in: rows, snapshot: snapshot)
    }

    private static func lastQuantity(for item: String, variety: String?, in rows: [Purchase],
                                     snapshot: LedgerSnapshot) -> String? {
        let kind = variety.map(ItemName.key)
        let electricity = LedgerQuantity.isElectricity(item)
        return rows.filter {
            guard let raw = $0.quantity, let value = LedgerQuantity.parse(raw) else { return false }
            return $0.variety.map(ItemName.key) == kind && (!electricity || value.unit == "kWh")
        }.max { lhs, rhs in
            if lhs.paidDay != rhs.paidDay { return lhs.paidDay < rhs.paidDay }
            let left = snapshot.recordedMS[lhs.id] ?? .min
            let right = snapshot.recordedMS[rhs.id] ?? .min
            if left != right { return left < right }
            return (snapshot.editHistory[lhs.id]?.first?.revision ?? lhs.revision) <
                (snapshot.editHistory[rhs.id]?.first?.revision ?? rhs.revision)
        }?.quantity
    }
}
