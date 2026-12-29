import Foundation
import Observation

/// The UI keeps only a committed snapshot. The store serializes all mutations,
/// including a retry after the device was locked mid-operation.
@MainActor
@Observable
final class LedgerSession {
    private(set) var snapshot: LedgerSnapshot?
    private(set) var isBusy = false
    private(set) var unavailable: String?
    @ObservationIgnored private let openStore: @Sendable () throws -> LedgerStore
    private var store: LedgerStore?
    private var generation = 0

    init(openStore: @escaping @Sendable () throws -> LedgerStore = { try LedgerStore.open() }) {
        self.openStore = openStore
    }

    func load() async {
        guard store == nil, !isBusy else { return }
        let token = generation
        isBusy = true
        unavailable = nil
        defer { if generation == token { isBusy = false } }
        do {
            let open = openStore
            let opened = try await Task.detached(priority: .userInitiated) { try open() }.value
            let current = try await opened.snapshot()
            guard generation == token else {
                await opened.close()
                return
            }
            store = opened
            snapshot = current
        } catch {
            if generation == token { unavailable = error.localizedDescription }
        }
    }

    func lock() {
        generation += 1
        snapshot = nil
        isBusy = false
        unavailable = "Unlock your iPhone to open your ledger."
        let old = store
        store = nil
        Task { await old?.close() }
    }

    enum Change {
        case add(PurchaseDraft)
        case confirm(LedgerCurrency, prices: [UUID: String] = [:])
        case discard(UUID)
        case edit(PurchaseDraft, Purchase)
        case undo(Purchase, UUID)
    }

    func apply(_ change: Change) async throws {
        guard let store, !isBusy else { throw LedgerError.unavailable }
        let token = generation
        isBusy = true
        defer { if generation == token { isBusy = false } }
        let next: LedgerSnapshot
        switch change {
        case .add(let draft): next = try await store.submit(draft)
        case .confirm(let currency, let prices): next = try await store.confirmCurrency(currency, prices: prices)
        case .discard(let id): next = try await store.discardPending(id: id)
        case .edit(let draft, let old): next = try await store.edit(draft, replacing: old)
        case .undo(let purchase, let id): next = try await store.undo(purchase, operationID: id)
        }
        guard generation == token else { throw LedgerError.unavailable }
        snapshot = next
    }
}

extension LedgerSnapshot {
    /// This header is scoped to one civil day and the selected currency only.
    /// A mixed or overflowing result must never appear as zero or a partial sum.
    func spending(on day: String) -> Int64? {
        var total: Int64 = 0
        for record in purchases where record.paidDay == day {
            let sum = total.addingReportingOverflow(record.amountMinor)
            guard record.currency == currency, !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return total
    }
}
