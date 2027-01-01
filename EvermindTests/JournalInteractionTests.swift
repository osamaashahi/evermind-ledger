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

    func testFeedbackOnlyReversesTheNewMixedSave() async throws {
        let store = try makeStore()
        let initial = try await send("Milk, Bread 150", to: store)
        let saved = try await store.confirmCurrency(currency)
        let first = try XCTUnwrap(JournalReceipt(from: initial, to: saved, removal: nil))
        XCTAssertEqual(first.highlighted.count, 2)
        guard case .undoSave(let paid, let open)? = first.undo else { return XCTFail("Missing first undo") }
        XCTAssertEqual(paid.map(\.item), ["Bread"])
        XCTAssertEqual(open.map(\.item), ["Milk"])
        let next = try await send("Tea 25, Eggs", to: store)
        let feedback = try XCTUnwrap(JournalReceipt(from: saved, to: next, removal: nil))
        guard case .undoSave(let purchases, let cards)? = feedback.undo else { return XCTFail("Missing undo") }
        let undone = try await store.undoSave(purchases, pending: cards)
        XCTAssertEqual(undone.purchases, saved.purchases)
        XCTAssertEqual(undone.waitingForPrice, saved.waitingForPrice)
        XCTAssertNil(JournalReceipt(from: next, to: undone, removal: nil))
        let part = try XCTUnwrap(undone.waitingForPrice.first)
        let priced = try await store.answer(PriceReply(part: part, amount: "300"))
        let receipt = try XCTUnwrap(JournalReceipt(from: undone, to: priced, removal: nil))
        XCTAssertNil(receipt.undo, "Completing a price must not offer to delete the expense")
    }

    func testFirstCurrencyDoesNotOfferToUndoUnrelatedCaptures() async throws {
        let store = try makeStore()
        _ = try await send("Coffee 4", to: store)
        let queue = try await send("Tea 7", to: store)
        let saved = try await store.confirmCurrency(currency)
        let receipt = try XCTUnwrap(JournalReceipt(from: queue, to: saved, removal: nil))
        XCTAssertEqual(receipt.highlighted.count, 2)
        XCTAssertNil(receipt.undo)
    }

    func testFeedbackReversesRemovalWithoutDuplicatingOrOfferingToEraseTheRestoration() async throws {
        let store = try makeStore()
        _ = try await send("Bread 20", to: store)
        let before = try await store.confirmCurrency(currency)
        let item = try XCTUnwrap(before.purchases.first)
        let operation = UUID()
        let removed = try await store.undo(item, operationID: operation)
        let receipt = try XCTUnwrap(JournalReceipt(from: before, to: removed, removal: (item, operation)))
        guard case .restoreExpense(let purchase, let id)? = receipt.undo else { return XCTFail("Missing restore") }
        let after = try await store.restoreExpense(purchase, removalID: id)
        let restored = try XCTUnwrap(JournalReceipt(from: removed, to: after, removal: nil))
        XCTAssertEqual(restored.highlighted, [item.id])
        XCTAssertNil(restored.undo)
        XCTAssertEqual(after.purchases.map(\.amountMinor), [2000])
    }
    #endif
}
