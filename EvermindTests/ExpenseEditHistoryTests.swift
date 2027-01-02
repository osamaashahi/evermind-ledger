#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ExpenseEditHistoryTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let day = "2026-02-01"

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("edits.sqlite")
    }

    private func draft(_ item: String, _ amount: String, on editedDay: String? = nil) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: amount, format: format, paidDay: editedDay ?? day)
    }

    func testDaybookOnlyMarksCorrectionsToExistingValues() {
        let id = UUID()
        func row(_ revision: Int64, amount: Int64 = 15000, quantity: String? = nil,
                 shop: String? = nil, variety: String? = nil, category: ExpenseCategory? = nil) -> Purchase {
            Purchase(id: id, lineID: UUID(), revision: revision, item: "Milk", amountMinor: amount,
                     currency: usd, paidDay: day, quantity: quantity, categoryOverride: category,
                     shop: shop, variety: variety)
        }
        func edited(_ current: Purchase, after history: [Purchase]) -> Bool {
            let snapshot = LedgerSnapshot(currency: usd, purchases: [current], pending: [],
                                          editHistory: [id: history])
            return Daybook.Entry.purchase(current).wasEdited(in: snapshot)
        }
        let original = row(1)
        let measured = row(2, quantity: "1 L")
        let complete = row(3, quantity: "1 L", shop: "West", variety: "Whole")
        XCTAssertFalse(edited(complete, after: [original, measured]))
        XCTAssertFalse(edited(complete, after: [original]))
        XCTAssertFalse(edited(row(2, category: original.category), after: [original]))
        XCTAssertTrue(edited(row(2, category: .dining), after: [original]))
        XCTAssertTrue(edited(row(2, amount: 16000, shop: "West"), after: [original]))
        XCTAssertTrue(edited(row(3, quantity: "2 L"), after: [original, measured]))
        XCTAssertTrue(edited(row(4, quantity: "1 L", shop: "West", variety: "Skim"), after: [complete]))
        XCTAssertTrue(edited(row(4, quantity: "1 L", variety: "Whole"), after: [complete]))
        // Removing a value and later filling it again still leaves a correction in history.
        XCTAssertTrue(edited(row(4, quantity: "1 L"), after: [original, measured, row(3)]))
    }

    func testDistinctEditsStayWithTheirPaymentAcrossRestartAndUndo() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let message = ChatInput(text: "Yogurt 150, Yogurt 60", day: day, format: format)
        _ = try await store.send(message)
        let initial = try await store.confirmCurrency(usd)
        let first = try XCTUnwrap(initial.purchases.first { $0.amountMinor == 15000 })
        let other = try XCTUnwrap(initial.purchases.first { $0.amountMinor == 6000 })
        XCTAssertTrue(initial.editHistory.isEmpty)
        let edited = try await store.edit(draft("Yogurt", "180"), replacing: first)
        let second = try XCTUnwrap(edited.purchases.first { $0.id == first.id })
        XCTAssertEqual(edited.editHistory[first.id], [first])
        XCTAssertNil(edited.editHistory[other.id])
        XCTAssertEqual(try edited.totals(on: day), [usd: 24000])
        let repeated = try await store.edit(draft("Yogurt", "180"), replacing: second)
        let third = try XCTUnwrap(repeated.purchases.first { $0.id == first.id })
        XCTAssertEqual(ExpenseEdits(third, history: repeated.editHistory[first.id] ?? []).previousPrice, first)
        let changed = try await store.edit(draft("Yogurt", "150"), replacing: third)
        let fourth = try XCTUnwrap(changed.purchases.first { $0.id == first.id })
        XCTAssertEqual(ExpenseEdits(fourth, history: changed.editHistory[first.id] ?? []).previousPrice, third)
        let moved = try await store.edit(draft("Greek yogurt", "150", on: "2026-01-31"), replacing: fourth)
        let latest = try XCTUnwrap(moved.purchases.first { $0.id == first.id })
        let edits = ExpenseEdits(latest, history: moved.editHistory[first.id] ?? [])
        XCTAssertEqual(edits.previousPrice, third)
        XCTAssertEqual(moved.editHistory[first.id]?.last?.item, "Yogurt")
        XCTAssertEqual(moved.editHistory[first.id]?.last?.paidDay, day)
        XCTAssertNil(ExpenseEdits(latest, history: [fourth]).previousPrice)
        XCTAssertNil(ExpenseEdits(latest, history: [other]).previousPrice)
        XCTAssertEqual(try moved.totals(on: day), [usd: 6000])
        XCTAssertEqual(try moved.totals(on: "2026-01-31"), [usd: 15000])
        await store.close()
        let opened = try LedgerStore(url: url)
        let history = try await opened.recoverConversation()
        XCTAssertEqual(history.editHistory[first.id], [first, second, third, fourth])
        XCTAssertEqual(history.messages.first?.input.text, message.text)
        XCTAssertEqual(history.messages.first?.parts.first?.operationID, first.id)
        let source = try await opened.source(for: latest)
        XCTAssertEqual(source.map(\.purchase), [latest, fourth, third, second, first])
        let undone = try await opened.undo(latest, operationID: UUID())
        XCTAssertEqual(undone.purchases, [other])
        XCTAssertEqual(undone.editHistory[first.id]?.last, latest)
    }

    func testChangedDraftIsNeverAPreviousPayment() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Bought yogurt for 150 and bread for 10", day: day, format: format)
        _ = try await store.send(input)
        _ = try await store.review(input.id, items: [.priced(draft("bread", "10.00")), .priced(draft("yogurt", "180"))])
        let saved = try await store.confirmCurrency(usd)
        let message = try XCTUnwrap(saved.messages.first)
        let yogurt = try XCTUnwrap(saved.purchases.first { $0.item == "yogurt" })
        let bread = try XCTUnwrap(saved.purchases.first { $0.item == "bread" })
        XCTAssertEqual(message.earlierInputPrice(for: yogurt), "150")
        XCTAssertNil(message.earlierInputPrice(for: bread))
        XCTAssertTrue(saved.editHistory.isEmpty)
        XCTAssertEqual(try saved.totals(on: day), [usd: 19000])
        let other = ChatInput(text: "Bought yogurt for 3 and yogurt for 4", day: day, format: format, currency: usd)
        _ = try await store.send(other)
        let changed = try await store.review(other.id, items: [.priced(draft("yogurt", "7"))])
        let renamed = try XCTUnwrap(changed.purchases.first { $0.amountMinor == 700 })
        XCTAssertNil(changed.messages.last?.earlierInputPrice(for: renamed))
    }

    func testReviewOfModelDraftShowsTypedPriceWithoutCreatingAPriorPayment() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Yogurt for 150", day: day, format: format)
        let sent = try await store.send(input, suggest: true)
        let attempt = try XCTUnwrap(sent.currentChatMessages.first?.suggestionAttempt)
        let prediction = V13Prediction(ready: true, event: true, readyScore: 0.9913047,
            intent: "purchase", item: .init(start: 0, end: 6), paid: .init(start: 11, end: 14))
        let ready = try await store.finishSuggestion(input.id, attempt: attempt, prediction: prediction)
        XCTAssertEqual(ready.currentChatMessages.first?.proposal?.entries.first?.amount, "150")
        _ = try await store.review(input.id, items: [.priced(draft("Yogurt", "180"))])
        let saved = try await store.confirmCurrency(usd)
        let purchase = try XCTUnwrap(saved.purchases.first)
        XCTAssertTrue(saved.editHistory.isEmpty)
        XCTAssertEqual(saved.currentChatMessages.first?.earlierInputPrice(for: purchase), "150")
        XCTAssertNil(saved.currentChatMessages.first?.parts.first?.evidence)
        XCTAssertNil(saved.currentChatMessages.first?.prediction)
        XCTAssertEqual(try saved.totals(on: day), [usd: 18000])
        XCTAssertNil(V13Prediction.typedPrice(in: input, for: "Yo"))
        XCTAssertNil(V13Prediction.typedPrice(in: input, for: "Bread"))
    }

    func testFirstCurrencyPriceRepairKeepsTypedPriceSeparate() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Yogurt 150", day: day, format: format)
        let sent = try await store.send(input)
        let draftID = try XCTUnwrap(sent.pending.first?.id)
        let saved = try await store.confirmCurrency(usd, prices: [draftID: "180"])
        let purchase = try XCTUnwrap(saved.purchases.first)
        XCTAssertEqual(saved.messages.first?.earlierInputPrice(for: purchase), "150")
        XCTAssertTrue(saved.editHistory.isEmpty)
        XCTAssertEqual(try saved.totals(on: day), [usd: 18000])
    }
}
#endif
