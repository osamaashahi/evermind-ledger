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
        let initial = try await send("Milk, Bread 150", to: store)
        let saved = try await store.confirmCurrency(currency)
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
