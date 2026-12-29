import Foundation
import Observation

/// The UI keeps only a committed snapshot. The store serializes all mutations,
/// including a retry after the device was locked mid-operation.
@MainActor
@Observable
final class LedgerSession {
    private(set) var snapshot: LedgerSnapshot? {
        didSet { version += 1 }
    }
    private(set) var version = 0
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
        case setDefault(LedgerCurrency)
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
        case .setDefault(let currency): next = try await store.setDefaultCurrency(currency)
        case .discard(let id): next = try await store.discardPending(id: id)
        case .edit(let draft, let old): next = try await store.edit(draft, replacing: old)
        case .undo(let purchase, let id): next = try await store.undo(purchase, operationID: id)
        }
        guard generation == token else { throw LedgerError.unavailable }
        snapshot = next
    }

    func spending(_ query: SpendingQuery) async throws -> SpendingReport {
        try await read { try await $0.spending(query) }
    }

    func source(for purchase: Purchase) async throws -> [PurchaseSource] {
        try await read { try await $0.source(for: purchase) }
    }

    private func read<Value: Sendable>(_ operation: (LedgerStore) async throws -> Value) async throws -> Value {
        guard let store else { throw LedgerError.unavailable }
        let token = version
        try Task.checkCancellation()
        let value = try await operation(store)
        try Task.checkCancellation()
        guard version == token else { throw CancellationError() }
        return value
    }
}

extension LedgerSnapshot {
    func totals(on day: String) throws -> [LedgerCurrency: Int64] {
        try purchases.lazy.filter { $0.paidDay == day }.subtotals()
    }
}
