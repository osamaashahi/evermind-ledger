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
    @ObservationIgnored private let evaluationInterpreter: (any ExpenseInterpreter)?
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private var attempts: [UUID: [Task<Void, Never>]] = [:]
    private(set) var backgroundFailure: String?

    // Only the evaluation harness opts into the historical automatic interpreter
    // pipeline. In the app, sending prose always stops at an editable draft.
    init(evaluationInterpreter: (any ExpenseInterpreter)? = nil,
         timeout: Duration = .seconds(15),
         openStore: @escaping @Sendable () throws -> LedgerStore = { try LedgerStore.open() }) {
        self.evaluationInterpreter = evaluationInterpreter
        self.timeout = timeout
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
            let current = try await opened.recoverConversation()
            guard generation == token else {
                await opened.close()
                return
            }
            store = opened
            snapshot = current
            reconcileAttempts(current)
        } catch {
            if generation == token { unavailable = error.localizedDescription }
        }
    }

    func lock() {
        generation += 1
        for tasks in attempts.values { tasks.forEach { $0.cancel() } }
        attempts.removeAll()
        backgroundFailure = nil
        snapshot = nil
        isBusy = false
        unavailable = "Unlock your iPhone to open your ledger."
        let old = store
        store = nil
        Task { await old?.close() }
    }

    enum Change {
        case send(ChatInput)
        case price(PriceReply)
        case confirmProposal(ExpenseProposal)
        case review(UUID, [PurchaseDraft])
        case discardCard(ChatPart)
        case discardChat(UUID)
        case retryChat(UUID)
        case finishChat(UUID, UUID, [ChatEntry]?)
        case add(PurchaseDraft)
        case confirm(LedgerCurrency, prices: [UUID: String] = [:], overriding: LedgerCurrency? = nil)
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
        case .send(let input):
            do {
                next = try await store.send(input, evaluateInterpreter: evaluationInterpreter != nil)
            } catch {
                // A separate capture may already be durable. Make that receipt
                // visible and keep its identity for Retry or Dismiss.
                guard let held = try? await store.snapshot(),
                      held.messages.contains(where: { $0.state == .received && $0.input == input })
                else { throw error }
                next = held
            }
        case .price(let reply): next = try await store.answer(reply)
        case .confirmProposal(let proposal): next = try await store.confirmProposal(proposal)
        case .review(let id, let drafts): next = try await store.review(id, drafts: drafts)
        case .discardCard(let part): next = try await store.discardCard(part)
        case .discardChat(let id): next = try await store.discardMessage(id)
        case .retryChat(let id):
            guard evaluationInterpreter != nil else { throw LedgerError.conflict }
            next = try await store.retryInterpretation(id)
        case .finishChat(let id, let attempt, let entries):
            guard evaluationInterpreter != nil else { throw LedgerError.conflict }
            next = try await store.finishInterpretation(id, attempt: attempt, entries: entries)
        case .add(let draft): next = try await store.submit(draft)
        case .confirm(let currency, let prices, let hint):
            next = try await store.confirmCurrency(currency, prices: prices, overriding: hint)
        case .setDefault(let currency): next = try await store.setDefaultCurrency(currency)
        case .discard(let id): next = try await store.discardPending(id: id)
        case .edit(let draft, let old): next = try await store.edit(draft, replacing: old)
        case .undo(let purchase, let id): next = try await store.undo(purchase, operationID: id)
        }
        guard generation == token else { throw LedgerError.unavailable }
        snapshot = next
        backgroundFailure = nil
        reconcileAttempts(next)
    }

    /// Keep timers independent of the interpreter. A task group would wait
    /// for even a non-cooperative interpreter before the user could recover.
    private func reconcileAttempts(_ current: LedgerSnapshot) {
        guard let interpreter = evaluationInterpreter else { return }
        let live = Set(current.messages.compactMap(\.attempt))
        for id in Array(attempts.keys) where !live.contains(id) {
            attempts.removeValue(forKey: id)?.forEach { $0.cancel() }
        }
        for message in current.messages {
            guard let attempt = message.attempt, attempts[attempt] == nil else { continue }
            let work = Task { [weak self, interpreter, input = message.input] in
                let proposals = try? await interpreter.interpret(input)
                guard !Task.isCancelled else { return }
                await self?.complete(input.id, attempt, proposals)
            }
            let timer = Task { [weak self, timeout, id = message.id] in
                do { try await Task.sleep(for: timeout) } catch { return }
                // Stop accepting this result before attempting a write. SQLite
                // may be busy or full while recording the timeout.
                work.cancel()
                await self?.complete(id, attempt, nil)
            }
            attempts[attempt] = [work, timer]
        }
    }

    private func complete(_ id: UUID, _ attempt: UUID, _ entries: [ChatEntry]?) async {
        // Short database commits share this gate. Model work never holds it.
        while isBusy {
            do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
        }
        guard !Task.isCancelled, attempts[attempt] != nil else { return }
        do {
            try await apply(.finishChat(id, attempt, entries))
        } catch {
            guard !Task.isCancelled else { return }
            backgroundFailure = error.localizedDescription
        }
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
