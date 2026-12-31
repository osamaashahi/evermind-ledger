#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class QuantityStorageTests: XCTestCase {
    private let day = "2026-02-01"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let jpy = LedgerCurrency(code: "JPY", scale: 0)

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("quantity.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    private func draft(_ item: String, _ amount: String, _ quantity: String?) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: amount, format: format, paidDay: day, quantity: quantity)
    }

    func testManualCardDoesNotChooseCurrencyAndSurvivesRestartAndPriceRepair() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let message = input("Manual · 1.5 L Café")
        let first = try await store.addUnpriced(message, item: "Café", quantity: "1.5 L")
        let part = try XCTUnwrap(first.waitingForPrice.first)
        XCTAssertTrue(first.purchases.isEmpty && first.pending.isEmpty)
        XCTAssertNil(first.currency)
        XCTAssertEqual(part.quantity, "1.5 L")
        let range = try XCTUnwrap(part.evidence?.itemRange)
        XCTAssertEqual(String(decoding: Array(message.text.utf8)[range], as: UTF8.self), "Café")
        let retry = try await store.addUnpriced(message, item: "Café", quantity: "1.5 L")
        XCTAssertEqual(retry, first)
        do {
            _ = try await store.confirmCurrency(usd)
            XCTFail("A missing price alone must not set the default currency")
        } catch LedgerError.currency {}
        let question = input("/today")
        let asked = try await store.send(question)
        await store.close()

        let reopened = try LedgerStore(url: url)
        let recovered = try await reopened.recoverConversation()
        XCTAssertEqual(recovered, asked)
        let reply = PriceReply(part: part, amount: "1.234", format: format)
        let held = try await reopened.answer(reply)
        XCTAssertEqual(held.pending.first?.quantity, "1.5 L")
        XCTAssertTrue(held.purchases.isEmpty)
        do {
            _ = try await reopened.confirmCurrency(usd)
            XCTFail("Precision errors must preserve the pending price")
        } catch AmountError.precision(_) {}
        let unchanged = try await reopened.snapshot()
        XCTAssertEqual(unchanged, held)
        let paid = try await reopened.confirmCurrency(usd, prices: [reply.id: "1.23"])
        let purchase = try XCTUnwrap(paid.purchases.first)
        XCTAssertEqual(purchase.quantity, "1.5 L")
        XCTAssertEqual(purchase.amountMinor, 123)
        XCTAssertEqual(paid.recordedMS[purchase.id], first.messages.first?.receivedMS)
        XCTAssertEqual(paid.messages.first?.parts.first?.quantity, "1.5 L")
        let trail = try await reopened.source(for: purchase)
        XCTAssertEqual(trail.first?.draft.quantity, "1.5 L")
        XCTAssertEqual(trail.first?.priorDraft?.quantity, "1.5 L")
        XCTAssertEqual(trail.first?.originalText, message.text)
        XCTAssertEqual(trail.first?.replyText, "1.234")
        let repeated = try await reopened.answer(reply)
        XCTAssertEqual(repeated, paid)
        let old = try await reopened.answer(for: question.id)
        XCTAssertEqual(old?.priceCards, ["1.5 L Café"])
        XCTAssertEqual(old?.totals, [:])
    }

    func testMeasuredSentenceNeedsApprovalAndKeepsOriginalUnitsInFrozenAnswer() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        _ = try await store.submit(draft("Tea", "1", nil))
        let initial = try await store.confirmCurrency(usd)
        let message = input("Bought 2L milk for 410 and bread for 150", usd)
        let held = try await store.send(message)
        XCTAssertEqual(held.purchases, initial.purchases)
        XCTAssertTrue(held.pending.isEmpty)
        let proposal = try XCTUnwrap(held.messages.first?.proposal)
        XCTAssertEqual(proposal.entries.map(\.quantity), ["2 L", nil])
        var forged = proposal.entries
        forged[0].quantity = "3 L"
        do {
            _ = try await store.confirmProposal(ExpenseProposal(id: message.id, day: day, currency: usd,
                                                                format: format, entries: forged))
            XCTFail("A proposal may not change quantities on confirmation")
        } catch LedgerError.conflict {}
        let approved = try await store.confirmProposal(proposal)
        let milk = try XCTUnwrap(approved.purchases.first { $0.item == "milk" })
        XCTAssertEqual(milk.quantity, "2 L")
        XCTAssertEqual(approved.messages.first?.parts.first?.quantity, "2 L")
        XCTAssertEqual(try approved.totals(on: day), [usd: 56_100])
        let question = input("/spent milk", usd)
        _ = try await store.send(question)
        let answer = try await store.answer(for: question.id)
        let frozen = try XCTUnwrap(answer)
        XCTAssertEqual(frozen.purchases, [milk])
        _ = try await store.setDefaultCurrency(jpy)
        let revised = try await store.edit(draft("milk", "405.50", "1.25 L"), replacing: milk)
        let current = try XCTUnwrap(revised.purchases.first { $0.id == milk.id })
        XCTAssertEqual(current.currency, usd)
        XCTAssertEqual(current.quantity, "1.25 L")
        XCTAssertEqual(current.amountMinor, 40_550)
        XCTAssertEqual(revised.recordedMS[current.id], approved.recordedMS[milk.id])
        XCTAssertEqual(revised.editHistory[milk.id], [milk])
        XCTAssertEqual(ExpenseEdits(current, history: [milk]).previousQuantity, "2 L")
        await store.close()

        let reader = try LedgerStore(url: url)
        let recovered = try await reader.snapshot()
        XCTAssertEqual(recovered, revised)
        let trail = try await reader.source(for: current)
        XCTAssertEqual(trail.map(\.purchase), [current, milk])
        XCTAssertEqual(trail.map(\.draft.quantity), ["1.25 L", "2 L"])
        let live = try await reader.spending(frozen.query)
        let historical = try await reader.spending(frozen.query, through: frozen.checkpoint)
        XCTAssertEqual(live.purchases, [current])
        XCTAssertEqual(historical.purchases, [milk])
        let undone = try await reader.undo(current, operationID: UUID())
        XCTAssertNil(undone.recordedMS[milk.id])
        XCTAssertEqual(undone.editHistory[milk.id]?.last, current)
        let unchanged = try await reader.answer(for: question.id)
        XCTAssertEqual(unchanged, frozen)
    }

    func testReviewPreservesOpenMeasurementAndBindsOriginalCurrencyForLateReply() async throws {
        let store = try LedgerStore(url: location())
        let message = input("500g rice 180, 2L milk ?")
        let review = try await store.send(message)
        let open = try XCTUnwrap(review.messages.first?.proposal?.entries.last)
        XCTAssertEqual(open.quantity, "2 L")
        let corrected = draft("rice", "110", "250 g")
        let held = try await store.review(message.id, items: [.priced(corrected), .unpriced(open)])
        XCTAssertEqual(held.messages.first?.parts.map(\.quantity), ["250 g", "2 L"])
        XCTAssertNil(held.messages.first?.parts.first?.evidence)
        let chosen = try await store.confirmCurrency(usd)
        let part = try XCTUnwrap(chosen.waitingForPrice.first)
        XCTAssertEqual(part.evidence, open)
        XCTAssertEqual(chosen.purchases.first?.quantity, "250 g")
        _ = try await store.setDefaultCurrency(jpy)
        let number = ChatInput(text: "410.50", day: "2026-02-02", format: format, currency: jpy)
        _ = try await store.send(number)
        let saved = try await store.answer(PriceReply(part: part, amount: number.text, format: format,
                                                      numberMessage: number.id))
        XCTAssertEqual(saved.purchases.first?.quantity, "2 L")
        XCTAssertEqual(saved.purchases.first?.paidDay, day)
        XCTAssertEqual(try saved.totals(on: day), [usd: 52_050])
        XCTAssertTrue(saved.waitingForPrice.isEmpty)
    }

    func testLegacyDraftAndManualMeasurementsPreserveExactReceipts() async throws {
        let url = location()
        let db = try SQLiteDatabase.open(at: url, migrations: [])
        let legacy = draft("Tea", "2.345", nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(legacy), as: UTF8.self)
        XCTAssertFalse(json.contains("quantity"))
        try db.insert("""
            INSERT INTO receipts(operation_id, kind, draft, received_ms, time_zone, locale)
            VALUES (?, 'add', ?, 123456, 'UTC', 'en_US')
            """, [.id(legacy.id), .text(json)])
        db.close()
        let store = try LedgerStore(url: url)
        let previous = try await store.submit(legacy)
        XCTAssertEqual(previous.pending, [legacy])
        let measured = draft("Rice", "125.99", "0.125 kg")
        _ = try await store.submit(measured)
        let saved = try await store.confirmCurrency(usd, prices: [legacy.id: "2.34"])
        let tea = try XCTUnwrap(saved.purchases.first { $0.item == "Tea" })
        XCTAssertNil(tea.quantity)
        XCTAssertEqual(saved.recordedMS[tea.id], 123456)
        let rice = try XCTUnwrap(saved.purchases.first { $0.id == measured.id })
        XCTAssertEqual(rice.quantity, "0.125 kg")
        XCTAssertEqual(rice.amountMinor, 12_599)
        let trail = try await store.source(for: rice)
        XCTAssertEqual(saved.recordedMS[rice.id], trail.first?.receivedMS)
        var changed = measured
        changed.quantity = "1 kg"
        do {
            _ = try await store.submit(changed)
            XCTFail("A retry cannot change the quantity")
        } catch LedgerError.conflict {}
        let cleared = try await store.edit(draft("Rice", "125.99", nil), replacing: rice)
        XCTAssertNil(cleared.purchases.first { $0.id == rice.id }?.quantity)
        XCTAssertEqual(cleared.editHistory[rice.id]?.first?.quantity, "0.125 kg")
        XCTAssertEqual(try cleared.totals(on: day), [usd: 12_833])
    }

    func testInvalidAndReplayedCardsCannotChangePendingAmounts() async throws {
        let store = try LedgerStore(url: location())
        for quantity in ["0 L", "2 unknown", "2 kg\n"] {
            do {
                _ = try await store.submit(draft("Tea", "10", quantity))
                XCTFail("Invalid quantities must not create receipts")
            } catch EntryError.invalidQuantity {}
        }
        let message = input("Tea ?")
        let original = try await store.addUnpriced(message, item: "Tea", quantity: nil)
        XCTAssertTrue(original.pending.isEmpty)
        do {
            _ = try await store.addUnpriced(message, item: "Tea", quantity: "2 L")
            XCTFail("A replay cannot replace existing evidence")
        } catch LedgerError.conflict {}
        do {
            _ = try await store.addUnpriced(input("Tea ?", usd), item: "Tea", quantity: nil)
            XCTFail("An unconfirmed currency cannot be supplied by the caller")
        } catch LedgerError.conflict {}
        let unchanged = try await store.snapshot()
        XCTAssertEqual(unchanged, original)
    }
}
#endif
