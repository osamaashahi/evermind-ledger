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
    @ObservationIgnored private let regionalCurrency: @Sendable () -> LedgerCurrency?
    @ObservationIgnored private let openStore: @Sendable () throws -> LedgerStore
    private var store: LedgerStore?
    @ObservationIgnored private var closing: Task<Void, Never>?
    private(set) var generation = 0
    /// Only whole-journal replacement or locking invalidates unrelated drafts.
    private(set) var journalIdentity = 0
    @ObservationIgnored private let evaluationInterpreter: (any ExpenseInterpreter)?
    @ObservationIgnored private let suggestionModel: (any SuggestionModel)?
    @ObservationIgnored private let timeout: Duration
    private struct Attempt {
        let work: Task<Void, Never>
        let timer: Task<Void, Never>
        var completing = false

        func cancel() {
            work.cancel()
            timer.cancel()
        }
    }
    @ObservationIgnored private var attempts: [UUID: Attempt] = [:]
    private var failedAttempts: [UUID: String] = [:]
    private var cleanupWarning: String?
    var backgroundFailure: String? { cleanupWarning ?? failedAttempts.values.first }

    func suggestionFailed(_ id: UUID) -> Bool { failedAttempts[id] != nil }

    // Only the evaluation harness opts into the historical automatic interpreter
    // pipeline. In the app, sending prose always stops at an editable draft.
    init(evaluationInterpreter: (any ExpenseInterpreter)? = nil,
         suggestionModel: (any SuggestionModel)? = nil,
         timeout: Duration = .seconds(15),
         regionalCurrency: @escaping @Sendable () -> LedgerCurrency? = { nil },
         openStore: @escaping @Sendable () throws -> LedgerStore = { try LedgerStore.open() }) {
        self.evaluationInterpreter = evaluationInterpreter
        self.suggestionModel = evaluationInterpreter == nil ? suggestionModel : nil
        self.timeout = timeout
        self.regionalCurrency = regionalCurrency
        self.openStore = openStore
    }

    func load() async {
        guard store == nil, !isBusy else { return }
        let token = generation
        isBusy = true
        unavailable = nil
        defer { if generation == token { isBusy = false } }
        do {
            // Closing SQLite can remove the WAL and shared-memory files.
            // Let that finish before a quick unlock checks their protection.
            if let closing {
                await closing.value
                guard generation == token else { return }
                self.closing = nil
            }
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

    private func invalidateJournal() {
        generation += 1
        isBusy = false
        for attempt in attempts.values { attempt.cancel() }
        attempts.removeAll()
        failedAttempts.removeAll()
        cleanupWarning = nil
    }

    func lock() {
        journalIdentity += 1
        invalidateJournal()
        snapshot = nil
        unavailable = "Unlock your iPhone to open your ledger."
        if let old = store {
            store = nil
            closing = Task { await old.close() }
        }
    }

    enum Change {
        case newChat(keepingDrafts: Set<UUID> = [])
        case selectChat(UUID)
        case renameChat(UUID, String)
        case send(ChatInput)
        case journalDetails(ChatInput)
        case saveJournal(ChatInput, [ChatEntry], quantities: [Int: String] = [:])
        case price(PriceReply)
        case editPending(ChatPart, PendingItemDetails)
        case recoverDraftCurrency(ChatMessage)
        case confirmProposal(ExpenseProposal)
        case review(UUID, [ReviewedExpense])
        case discardChat(UUID)
        case retryChat(UUID)
        case finishChat(UUID, UUID, [ChatEntry]?)
        case finishSuggestion(UUID, UUID, V13Prediction?)
        case add(PurchaseDraft)
        case addUnpriced(ChatInput, item: String, quantity: String?, shop: String? = nil, variety: String? = nil)
        case confirm(LedgerCurrency, prices: [UUID: String] = [:], overriding: LedgerCurrency? = nil)
        case setDefault(LedgerCurrency)
        case edit(PurchaseDraft, Purchase)
    }

    // A typed ISO code or an unfinished currency selection retains its own
    // confirmation flow. Never apply a regional default to existing receipts.
    func entryCurrency(for input: ChatInput? = nil) -> LedgerCurrency? {
        guard let snapshot else { return nil }
        if let currency = input?.currency ?? snapshot.currency { return currency }
        guard snapshot.pending.isEmpty, input?.currencyHint == nil else { return nil }
        return regionalCurrency()
    }

    private func submittedIDs(_ change: Change, in current: LedgerSnapshot) -> Set<UUID> {
        let messageID: UUID
        switch change {
        case .add(let draft): return [draft.id]
        case .price(let reply): return [reply.id]
        case .saveJournal(let input, _, _): messageID = input.id
        case .review(let id, _): messageID = id
        case .confirmProposal(let proposal): messageID = proposal.id
        default: return []
        }
        let parts = current.messages.first { $0.id == messageID }?.parts ?? []
        return Set(parts.compactMap(\.operationID))
    }

    func apply(_ change: Change) async throws {
        guard let store, !isBusy else { throw LedgerError.unavailable }
        let token = generation
        isBusy = true
        defer { if generation == token { isBusy = false } }
        let firstCurrency = snapshot?.currency == nil ? entryCurrency() : nil
        var next: LedgerSnapshot
        switch change {
        case .newChat(let drafts): next = try await store.newChat(keepingDrafts: drafts)
        case .selectChat(let id): next = try await store.selectChat(id)
        case .renameChat(let id, let title): next = try await store.renameChat(id, title: title)
        case .saveJournal(let input, let entries, let quantities):
            next = try await store.saveJournalEntries(input, entries: entries, quantities: quantities)
        case .journalDetails(let input), .send(let input):
            let standalone: Bool
            if case .journalDetails = change { standalone = true } else { standalone = false }
            do {
                next = try await store.send(input, evaluateInterpreter: !standalone && evaluationInterpreter != nil,
                                            suggest: suggestionModel != nil, standalone: standalone)
            } catch {
                // A separate capture may already be durable. Make that receipt
                // visible and keep its identity for Retry or Dismiss.
                guard let held = try? await store.snapshot(),
                      held.messages.contains(where: { $0.state == .received && $0.input == input })
                else { throw error }
                next = held
            }
        case .recoverDraftCurrency(let message): next = try await store.recoverDraftCurrency(message)
        case .editPending(let part, let details): next = try await store.editPending(part, details: details)
        case .price(let reply): next = try await store.answer(reply)
        case .confirmProposal(let proposal): next = try await store.confirmProposal(proposal)
        case .review(let id, let items): next = try await store.review(id, items: items)
        case .discardChat(let id): next = try await store.discardMessage(id)
        case .retryChat(let id):
            guard evaluationInterpreter != nil else { throw LedgerError.conflict }
            next = try await store.retryInterpretation(id)
        case .finishChat(let id, let attempt, let entries):
            guard evaluationInterpreter != nil else { throw LedgerError.conflict }
            next = try await store.finishInterpretation(id, attempt: attempt, entries: entries)
        case .finishSuggestion(let id, let attempt, let prediction):
            next = try await store.finishSuggestion(id, attempt: attempt, prediction: prediction)
        case .add(let draft): next = try await store.submit(draft)
        case .addUnpriced(let input, let item, let quantity, let shop, let variety):
            next = try await store.addUnpriced(input, item: item, quantity: quantity, shop: shop, variety: variety)
        case .confirm(let currency, let prices, let hint):
            next = try await store.confirmCurrency(currency, prices: prices, overriding: hint)
        case .setDefault(let currency):
            if snapshot?.currency == nil { next = try await store.chooseInitialCurrency(currency) }
            else { next = try await store.setDefaultCurrency(currency) }
        case .edit(let draft, let old): next = try await store.edit(draft, replacing: old)
        }
        guard generation == token else { throw LedgerError.unavailable }
        // Only the purchase the user just saved can establish the default.
        // Interruptions and unsupported precision leave a recoverable draft.
        if let firstCurrency, next.currency == nil, !next.pending.isEmpty,
           next.messages.currencyHint(for: next.pending) == nil {
            let ids = Set(next.pending.map(\.id))
            if ids == submittedIDs(change, in: next) {
                do {
                    next = try await store.confirmCurrency(firstCurrency, only: ids)
                } catch {
                    // The initial capture is already durable. Surface it in
                    // the currency picker rather than inviting another save.
                    next = try await store.snapshot()
                }
                guard generation == token else { throw LedgerError.unavailable }
            }
        }
        snapshot = next
        reconcileAttempts(next)
    }

    /// Keep timers independent of the interpreter. A task group would wait
    /// for even a non-cooperative interpreter before the user could recover.
    private func reconcileAttempts(_ current: LedgerSnapshot) {
        let live = Set(current.messages.compactMap { $0.suggestionAttempt ?? $0.attempt })
        for id in Array(attempts.keys) where !live.contains(id) {
            attempts.removeValue(forKey: id)?.cancel()
        }
        if !failedAttempts.isEmpty {
            failedAttempts = failedAttempts.filter { live.contains($0.key) }
        }
        for message in current.messages {
            let input = message.input
            if let attempt = message.suggestionAttempt, let suggestionModel {
                start(attempt, onTimeout: .finishSuggestion(input.id, attempt, nil)) {
                    let prediction = try? await suggestionModel.predict(input.text)
                    return .finishSuggestion(input.id, attempt, prediction)
                }
            } else if let attempt = message.attempt, let evaluationInterpreter {
                start(attempt, onTimeout: .finishChat(input.id, attempt, nil)) {
                    let entries = try? await evaluationInterpreter.interpret(input)
                    return .finishChat(input.id, attempt, entries)
                }
            }
        }
    }

    private func start(_ attempt: UUID, onTimeout: Change, operation: @escaping @MainActor () async -> Change) {
        guard attempts[attempt] == nil, failedAttempts[attempt] == nil else { return }
        let work = Task { [weak self] in
            let result = await operation()
            await self?.complete(result, attempt: attempt, timedOut: false)
        }
        let timer = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            await self?.complete(onTimeout, attempt: attempt, timedOut: true)
        }
        attempts[attempt] = Attempt(work: work, timer: timer)
    }

    private func complete(_ result: Change, attempt: UUID, timedOut: Bool) async {
        // Claim on the main actor before waiting for a database turn. A late
        // timeout must not cancel a prediction that is already committing.
        guard !Task.isCancelled, var pair = attempts[attempt], !pair.completing else { return }
        pair.completing = true
        attempts[attempt] = pair
        if timedOut { pair.work.cancel() } else { pair.timer.cancel() }

        // Retry the same token-checked write once. Never repeat inference on
        // a storage error. Users can still edit or delete a failed draft.
        for pass in 0...1 {
            while isBusy {
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
            }
            guard !Task.isCancelled, attempts[attempt] != nil else { return }
            do {
                try await apply(result)
                return
            } catch {
                guard !Task.isCancelled else { return }
                if pass == 0 {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                } else {
                    attempts.removeValue(forKey: attempt)
                    failedAttempts[attempt] = error.localizedDescription
                }
            }
        }
    }

    func previewMerge(_ archive: Data) async throws -> MergePreview {
        try await read { try await $0.previewMerge(archive) }
    }

    func mergeBackup(_ archive: Data, expected: MergePreview) async throws {
        guard let store, !isBusy else { throw LedgerError.unavailable }
        let token = generation
        isBusy = true
        defer { if generation == token { isBusy = false } }
        let merged = try await store.mergeBackup(archive, expected: expected)
        guard token == generation else { throw LedgerError.unavailable }
        snapshot = merged
        reconcileAttempts(merged)
    }

    func restoreEligibility() async throws -> RestoreEligibility {
        try await read { try await $0.restoreEligibility() }
    }

    #if canImport(CryptoKit)
    func backup() async throws -> JournalBackup {
        try await read { try await $0.backup() }
    }
    #endif

    // The caller must explicitly request erase. A failed restore can never
    // fall back to replacing existing data.
    enum JournalChange {
        case restore(Data)
        case erase
        case erasePurchase(Purchase)
        case eraseEntries([Purchase], pending: [ChatPart] = [])
        case eraseDraft(PurchaseDraft)
        case eraseReview(ChatMessage)
    }

    func replaceJournal(_ change: JournalChange) async throws {
        guard let store, !isBusy else { throw LedgerError.unavailable }
        let token = generation
        isBusy = true
        defer { if generation == token { isBusy = false } }
        let result: (snapshot: LedgerSnapshot, cleaned: Bool)
        switch change {
        case .restore(let data): result = (try await store.restoreArchive(data), true)
        case .erasePurchase(let purchase): result = try await store.erasePurchase(purchase)
        case .eraseEntries(let purchases, let pending):
            result = try await store.eraseEntries(purchases, pending: pending)
        case .eraseDraft(let draft): result = try await store.eraseDraft(draft)
        case .eraseReview(let message): result = try await store.eraseReview(message)
        case .erase: result = try await store.eraseJournal()
        }
        guard generation == token else { throw LedgerError.unavailable }
        switch change {
        case .erase, .restore:
            journalIdentity += 1
            JournalBackupStatus.clear()
            invalidateJournal()
        case .erasePurchase, .eraseEntries, .eraseDraft, .eraseReview:
            // Invalidate stale reads and editors, preserving work on surviving
            // messages. Only a whole-journal replacement cancels every attempt.
            generation += 1
            isBusy = false
            reconcileAttempts(result.snapshot)
        }
        snapshot = result.snapshot
        cleanupWarning = result.cleaned ? nil : JournalFileError.checkpoint.localizedDescription
    }

    func spending(_ query: SpendingQuery) async throws -> SpendingReport {
        try await read { try await $0.spending(query) }
    }

    // Saved answers outlive changes to the ledger version. Only locking or
    // reopening the database can invalidate a read of an immutable answer.
    func answer(for messageID: UUID) async throws -> SpendingReport? {
        guard let store else { throw LedgerError.unavailable }
        let token = generation
        try Task.checkCancellation()
        let report = try await store.answer(for: messageID)
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
        return report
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
