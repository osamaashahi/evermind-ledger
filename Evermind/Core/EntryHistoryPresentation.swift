/// The source reader returns the cited revision first, followed by its ancestors.
/// Compare adjacent saved values, never the unsaved form or a later live revision.
struct EntryHistoryPresentation {
    enum Field: Hashable { case item, amount, quantity, shop, variety, day, category }

    struct Edit: Identifiable {
        let previous: Purchase
        let source: PurchaseSource
        let fields: [Field]
        var id: Int64 { source.id }

        var additionsOnly: Bool {
            fields.allSatisfy { field in
                switch field {
                case .quantity: previous.quantity == nil
                case .shop: previous.shop == nil
                case .variety: previous.variety == nil
                default: false
                }
            }
        }
    }

    let original: PurchaseSource
    let edits: [Edit]
    let unchanged: [PurchaseSource]

    init?(_ history: [PurchaseSource]) {
        guard let original = history.last else { return nil }
        self.original = original
        var edits: [Edit] = []
        var unchanged: [PurchaseSource] = []
        for (source, earlier) in zip(history, history.dropFirst()) {
            let old = earlier.purchase
            let new = source.purchase
            var fields: [Field] = []
            if old.item != new.item { fields.append(.item) }
            if old.amountMinor != new.amountMinor || old.currency != new.currency { fields.append(.amount) }
            if old.quantity != new.quantity { fields.append(.quantity) }
            if old.shop != new.shop { fields.append(.shop) }
            if old.variety != new.variety { fields.append(.variety) }
            if old.paidDay != new.paidDay { fields.append(.day) }
            if old.item == new.item && old.category != new.category { fields.append(.category) }
            if fields.isEmpty {
                // Retain the time of a save that only changed input formatting.
                unchanged.append(source)
            } else {
                edits.append(Edit(previous: old, source: source, fields: fields))
            }
        }
        self.edits = edits
        self.unchanged = unchanged
    }
}
