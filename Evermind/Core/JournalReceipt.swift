import Foundation

/// Derive feedback from committed changes, never from the parser's prediction.
/// A price completion isn't a new purchase the user can safely discard with Undo.
struct JournalReceipt: Identifiable {
    enum Event {
        case saved([Purchase], [ChatPart])
        case confirmed([Purchase])
        case updated(Purchase)
    }

    let id = UUID()
    let event: Event

    var highlighted: Set<UUID> {
        switch event {
        case .saved(let purchases, let pending): return Set(purchases.map(\.id) + pending.map(\.id))
        case .confirmed(let items): return Set(items.map(\.id))
        case .updated(let item): return [item.id]
        }
    }

    var undo: LedgerSession.JournalChange? {
        switch event {
        case .saved(let purchases, let pending): return .eraseEntries(purchases, pending: pending)
        case .updated, .confirmed: return nil
        }
    }

    init?(from before: LedgerSnapshot, to after: LedgerSnapshot) {
        let prior = Dictionary(uniqueKeysWithValues: before.purchases.map { ($0.id, $0.revision) })
        let added = after.purchases.filter { prior[$0.id] == nil }
        let waiting = Set(before.waitingForPrice.map(\.id))
        let pending = after.waitingForPrice.filter { !waiting.contains($0.id) }
        if added.isEmpty && pending.isEmpty {
            guard let changed = after.purchases.first(where: { prior[$0.id] != $0.revision }) else { return nil }
            event = .updated(changed)
        } else if let item = added.first, added.count == 1, after.messages.contains(where: {
            $0.parts.contains { $0.operationID == item.id && ($0.replyText != nil || waiting.contains($0.id)) }
        }) {
            event = .confirmed([item])
        } else {
            // Confirming a previously captured draft may repair its price
            // (new ID), or include unpriced siblings edited since capture.
            // Deleting the resulting payment cannot restore that draft.
            if !added.isEmpty, !before.pending.isEmpty {
                event = .confirmed(added)
                return
            }
            if !after.pending.isEmpty && after.pending.count > before.pending.count { return nil }
            event = .saved(added, pending)
        }
    }
}
