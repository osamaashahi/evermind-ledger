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
            // A first-currency choice may commit several older drafts as well.
            // Never offer a single undo that silently affects unrelated receipts.
            if before.currency == nil, !added.isEmpty {
                let ids = Set(added.map(\.id))
                let sources = after.messages.filter { $0.parts.contains { part in
                    part.operationID.map(ids.contains) == true
                } }
                if sources.count == 1, let source = sources.first,
                   !source.parts.contains(where: { $0.replyText != nil }),
                   Set(source.parts.compactMap(\.operationID)) == ids {
                    event = .saved(added, source.parts.filter(\.needsPrice))
                    return
                }
                if added.count > 1 { event = .confirmed(added); return }
            }
            if !after.pending.isEmpty && after.pending.count > before.pending.count { return nil }
            event = .saved(added, pending)
        }
    }
}
