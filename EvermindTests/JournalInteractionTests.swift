import Foundation
import XCTest
@testable import Evermind

final class JournalInteractionTests: XCTestCase {
    private let today = "2026-11-02"
    private let yesterday = "2026-11-01"
    private let currency = LedgerCurrency(code: "USD", scale: 2)

    func testDraftPinsFirstDateAndCanExplicitlyMove() {
        let snapshot = LedgerSnapshot(currency: currency, purchases: [], pending: [])
        let id = snapshot.activeChatID
        var drafts = ChatComposers()
        drafts.update("Milk", in: id, day: yesterday)
        drafts.update("Milk 250", in: id, day: today)
        let captured = drafts.journalInput(in: snapshot, selected: today, today: today)
        XCTAssertEqual(captured.day, yesterday)
        drafts.finish(captured, succeeded: false)
        XCTAssertEqual(drafts.journalInput(in: snapshot, selected: today, today: today), captured)
        let euro = LedgerCurrency(code: "EUR", scale: 2)
        let setup = LedgerSnapshot(currency: euro, purchases: [], pending: [])
        let retyped = drafts.journalInput(in: setup, selected: today, today: today)
        XCTAssertEqual(retyped.currency, euro)
        XCTAssertEqual(retyped.day, yesterday)
        XCTAssertEqual(retyped.format, captured.format)
        XCTAssertNotEqual(retyped.id, captured.id)
        drafts.moveDraft(in: id, to: today)
        let moved = drafts.journalInput(in: snapshot, selected: yesterday, today: today)
        XCTAssertEqual(moved.day, today)
        XCTAssertNotEqual(captured.id, moved.id)
        XCTAssertEqual(moved.text, "Milk 250")
        drafts.finish(moved, succeeded: true)
        XCTAssertEqual(drafts.journalInput(in: snapshot, selected: yesterday, today: today).day, yesterday)
        drafts.update("How much did I spend today?", in: id, day: yesterday)
        XCTAssertEqual(drafts.journalInput(in: snapshot, selected: yesterday, today: today).day, today)
    }

    #if canImport(SQLite3)
    private func makeStore() throws -> LedgerStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return try LedgerStore(url: folder.appendingPathComponent("journal.sqlite"))
    }

    private func send(_ text: String, to store: LedgerStore) async throws -> LedgerSnapshot {
        let state = try await store.snapshot()
        let input = ChatInput(text: text, day: today, currency: state.currency)
        guard case .entries(let entries) = ConversationParser.journalRoute(input, known: state.knownNames)
        else { throw LedgerError.conflict }
        return try await store.saveJournalEntries(input, entries: entries)
    }

    @MainActor
    func testRegionalDefaultOnlyAppliesToNewlySavedExpenses() async throws {
        let store = try makeStore()
        let usd = currency
        let session = LedgerSession(regionalCurrency: { usd }) { store }
        await session.load()
        XCTAssertEqual(session.entryCurrency(), usd)
        XCTAssertNil(session.snapshot?.currency)
        let input = ChatInput(text: "2 lb apples 5, Milk", day: today)
        guard case .entries(let entries) = ConversationParser.journalRoute(input, known: []) else {
            return XCTFail(input.text)
        }
        try await session.apply(.saveJournal(input, entries))
        let first = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(first.currency, usd)
        XCTAssertEqual(first.purchases.first?.amountMinor, 500)
        XCTAssertEqual(first.purchases.first?.quantity, "2 lb")
        XCTAssertEqual(first.waitingForPrice.count, 1)
        let eur = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        try await session.apply(.setDefault(eur))
        XCTAssertEqual(session.entryCurrency(), eur)
        XCTAssertEqual(session.snapshot?.purchases.first?.currency, usd)
    }

    @MainActor
    func testExplicitCurrencyAndUnfinishedReceiptsAreNeverAutoConfirmed() async throws {
        let store = try makeStore()
        let usd = currency
        let session = LedgerSession(regionalCurrency: { usd }) { store }
        await session.load()
        let input = ChatInput(text: "Tea 5 EUR", day: today)
        XCTAssertNil(session.entryCurrency(for: input))
        guard case .entries(let entries) = ConversationParser.journalRoute(input, known: []) else {
            return XCTFail(input.text)
        }
        try await session.apply(.saveJournal(input, entries))
        XCTAssertNil(session.snapshot?.currency)
        XCTAssertNil(session.entryCurrency())
        let draft = PurchaseDraft(id: UUID(), item: "Bread", amount: "3", format: AmountFormat(), paidDay: today)
        try await session.apply(.add(draft))
        XCTAssertEqual(session.snapshot?.pending.count, 2)
        XCTAssertEqual(session.snapshot?.purchases.count, 0)
        do {
            _ = try await store.confirmCurrency(usd, only: [draft.id])
            XCTFail("A stale save must never confirm another draft")
        } catch LedgerError.conflict {}
    }

    @MainActor
    func testRegionalCurrencyDoesNotRoundAnIncompatiblePrice() async throws {
        let store = try makeStore()
        let yen = try XCTUnwrap(LedgerCurrency.lookup("JPY"))
        let session = LedgerSession(regionalCurrency: { yen }) { store }
        await session.load()
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "4.50", format: AmountFormat(locale: Locale(identifier: "en_US")), paidDay: today)
        try await session.apply(.add(draft))
        XCTAssertNil(session.snapshot?.currency)
        XCTAssertEqual(session.snapshot?.pending.first?.amount, "4.50")
        XCTAssertEqual(session.snapshot?.purchases.count, 0)
    }

    func testCountedPurchaseUsesTotalAndPreservesOtherItems() async throws {
        let store = try makeStore()
        _ = try await send("6 oranges for 170", to: store)
        let first = try await store.confirmCurrency(currency)
        let oranges = try XCTUnwrap(first.purchases.first)
        XCTAssertEqual(oranges.item, "oranges")
        XCTAssertEqual(oranges.quantity, "6 pcs")
        XCTAssertEqual(oranges.amountMinor, 17000)
        XCTAssertEqual(first.pendingCount, 0)
        let latest = try await send("6 oranges for 170, Carrots 50", to: store)
        XCTAssertEqual(latest.purchases.count, 3)
        XCTAssertEqual(latest.purchases.first { $0.item == "Carrots" }?.amountMinor, 5000)
        XCTAssertEqual(try latest.totals(on: today)[currency], 39000)
    }

    func testFeedbackOnlyReversesTheNewMixedSave() async throws {
        let store = try makeStore()
        let initial = try await store.snapshot()
        let waiting = try await send("Milk, Bread 150", to: store)
        let saved = try await store.confirmCurrency(currency)
        // Automatic first-currency setup is a single observable transition.
        XCTAssertNil(JournalReceipt(from: waiting, to: saved)?.undo)
        let first = try XCTUnwrap(JournalReceipt(from: initial, to: saved))
        XCTAssertEqual(first.highlighted.count, 2)
        guard case .eraseEntries(let paid, let open)? = first.undo else { return XCTFail("Missing first undo") }
        XCTAssertEqual(paid.map(\.item), ["Bread"])
        XCTAssertEqual(open.map(\.item), ["Milk"])
        let next = try await send("Tea 25, Eggs", to: store)
        let feedback = try XCTUnwrap(JournalReceipt(from: saved, to: next))
        guard case .eraseEntries(let purchases, let cards)? = feedback.undo else { return XCTFail("Missing undo") }
        let undone = try await store.eraseEntries(purchases, pending: cards).snapshot
        XCTAssertEqual(undone.messages, saved.messages)
        XCTAssertEqual(undone.purchases, saved.purchases)
        XCTAssertEqual(undone.waitingForPrice, saved.waitingForPrice)
        XCTAssertNil(JournalReceipt(from: next, to: undone))
        let part = try XCTUnwrap(undone.waitingForPrice.first)
        let priced = try await store.answer(PriceReply(part: part, amount: "300"))
        let receipt = try XCTUnwrap(JournalReceipt(from: undone, to: priced))
        XCTAssertNil(receipt.undo, "Completing a price must not offer to delete the expense")
    }

    func testDelayedCurrencyConfirmationNeverErasesPreviousPendingEditsOrManualDrafts() async throws {
        let store = try makeStore()
        let waiting = try await send("Milk, Bread 150 USD", to: store)
        let edited = try await store.editPending(XCTUnwrap(waiting.waitingForPrice.first), details:
            PendingItemDetails(item: "Fresh milk", quantity: "2 L", paidDay: yesterday))
        let saved = try await store.confirmCurrency(currency)
        let feedback = try XCTUnwrap(JournalReceipt(from: edited, to: saved))
        XCTAssertNil(feedback.undo)
        XCTAssertEqual(feedback.highlighted, Set(saved.purchases.map(\.id)))
        XCTAssertEqual(saved.waitingForPrice, edited.waitingForPrice)
        let other = try makeStore()
        let draft = PurchaseDraft(id: UUID(), item: "Coffee", amount: "2", format: AmountFormat(), paidDay: today)
        let pending = try await other.submit(draft)
        let repaired = try await other.confirmCurrency(currency, prices: [draft.id: "3"])
        XCTAssertNil(JournalReceipt(from: pending, to: repaired)?.undo)
    }

    func testActiveManualNamesAndEditsUseTheSameLabelsAsJournalPosting() async throws {
        let store = try makeStore()
        _ = try await store.chooseInitialCurrency(currency)
        let draft = PurchaseDraft(id: UUID(), item: "Fresh milk", amount: "2", format: AmountFormat(), paidDay: today)
        let manual = try await store.submit(draft)
        XCTAssertTrue(manual.knownNames.contains("fresh milk"))
        let correction = PurchaseDraft(id: UUID(), item: "Soya milk", amount: "3", format: draft.format, paidDay: today)
        let renamed = try await store.edit(correction, replacing: XCTUnwrap(manual.purchases.first))
        XCTAssertEqual(renamed.knownNames, ["soya milk"])
        let repeated = try await send("Soya milk 5", to: store)
        XCTAssertEqual(repeated.purchases.count, 2)
        let removed = try await store.eraseEntries(repeated.purchases).snapshot
        XCTAssertTrue(removed.knownNames.isEmpty)
    }

    func testFirstCurrencyDoesNotOfferToUndoUnrelatedCaptures() async throws {
        let store = try makeStore()
        _ = try await send("Coffee 4", to: store)
        let queue = try await send("Tea 7", to: store)
        let saved = try await store.confirmCurrency(currency)
        let receipt = try XCTUnwrap(JournalReceipt(from: queue, to: saved))
        XCTAssertEqual(receipt.highlighted.count, 2)
        XCTAssertNil(receipt.undo)
    }

    func testPermanentDeleteHasNoUndoOrHiddenHistory() async throws {
        let store = try makeStore()
        _ = try await send("Bread 20", to: store)
        let before = try await store.confirmCurrency(currency)
        let item = try XCTUnwrap(before.purchases.first)
        let after = try await store.erasePurchase(item).snapshot
        XCTAssertNil(JournalReceipt(from: before, to: after))
        XCTAssertTrue(after.editHistory.isEmpty)
        XCTAssertTrue(after.messages.isEmpty)
        XCTAssertTrue(after.purchases.isEmpty)
    }
    #endif
}
