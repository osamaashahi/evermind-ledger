#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class PendingDetailsTests: XCTestCase {
    private let day = "2026-11-30"
    private let earlier = "2026-11-28"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("pending.sqlite")
    }

    func testReviewCanExplicitlyKeepAnAmbiguousItemWithoutInventingEvidence() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Dragon fruit", day: day, format: format)
        let initial = try await store.send(input, standalone: true)
        XCTAssertEqual(initial.messages.first?.state, .review)
        XCTAssertTrue(initial.waitingForPrice.isEmpty)
        let quantity = try XCTUnwrap(LedgerQuantity.entered("6", decimalSeparator: "."))
        let details = PendingItemDetails(item: "Dragon fruit", quantity: quantity.label, paidDay: earlier)
        let held = try await store.review(input.id, items: [.manualPending(details)])
        let part = try XCTUnwrap(held.waitingForPrice.first)
        XCTAssertEqual(held.messages.first?.input, input)
        XCTAssertEqual(part.item, details.item)
        XCTAssertEqual(part.quantity, "6 pcs")
        XCTAssertNil(part.evidence)
        XCTAssertTrue(held.purchases.isEmpty && held.pending.isEmpty)
        XCTAssertNil(held.currency)
        XCTAssertEqual(Daybook(held).unfinished.map(\.id), [earlier])
        do {
            _ = try await store.review(input.id, items: [.manualPending(details)])
            XCTFail("A second tap must not create another card")
        } catch LedgerError.conflict {}
        let archive = try await store.archive()
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(archive)
        XCTAssertEqual(restored, held)
        let deleted = try await copy.eraseEntries([], pending: [part])
        XCTAssertTrue(deleted.snapshot.messages.isEmpty)
        let after = try await copy.archive()
        let file = try JSONDecoder().decode(JournalArchive.self, from: after)
        XCTAssertEqual(file.rows["pending_details"]?.count, 0)
    }

    func testEditSurvivesRestartMovesDayAndClearsQuantityWithoutChangingSource() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        _ = try await store.chooseInitialCurrency(usd)
        let input = ChatInput(text: "2 L Milk", day: day, format: format, currency: usd)
        let open = try await store.addUnpriced(input, item: "Milk", quantity: "2 L")
        let part = try XCTUnwrap(open.waitingForPrice.first)
        let edit = PendingItemDetails(item: "Cream", quantity: nil, paidDay: earlier)
        let held = try await store.editPending(part, details: edit)
        let edited = try XCTUnwrap(held.waitingForPrice.first)
        XCTAssertEqual(edited.id, part.id)
        XCTAssertEqual(edited.evidence, part.evidence)
        XCTAssertEqual(held.messages.first?.input, input)
        XCTAssertNil(edited.quantity)
        XCTAssertEqual(Daybook(held).unfinished.map(\.id), [earlier])
        XCTAssertTrue(held.purchases.isEmpty && held.pending.isEmpty)
        await store.close()
        let reopened = try LedgerStore(url: url)
        let recovered = try await reopened.recoverConversation()
        XCTAssertEqual(recovered, held)
        let old = try await reopened.spending(SpendingQuery(items: .all, from: day))
        let new = try await reopened.spending(SpendingQuery(items: .named(["cream"]), from: earlier, until: day))
        XCTAssertTrue(old.priceCards.isEmpty)
        XCTAssertEqual(new.priceCards, ["Cream"])
        do {
            _ = try await reopened.answer(PriceReply(part: part, amount: "5", format: format))
            XCTFail("An old price sheet cannot override a newer edit")
        } catch LedgerError.conflict {}
        let saved = try await reopened.answer(PriceReply(part: edited, amount: "5", format: format))
        XCTAssertEqual(saved.purchases.first?.item, "Cream")
        XCTAssertEqual(saved.purchases.first?.paidDay, earlier)
        XCTAssertNil(saved.purchases.first?.quantity)
        XCTAssertNil(saved.messages.first?.parts.first?.quantity)
        XCTAssertEqual(saved.messages.first?.parts.first?.evidence, part.evidence)
        XCTAssertEqual(try saved.totals(on: earlier), [usd: 500])
        let archive = try await reopened.archive()
        let file = try JSONDecoder().decode(JournalArchive.self, from: archive)
        XCTAssertEqual(file.rows["pending_details"]?.count, 0)
    }

    func testPriceAndCorrectionAreOneWriteAndReplayChecksTheWholeDraft() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.chooseInitialCurrency(usd)
        let input = ChatInput(text: "Milk ?, Bread ?", day: day, format: format, currency: usd)
        let held = try await store.send(input)
        let milk = try XCTUnwrap(held.waitingForPrice.first)
        let details = PendingItemDetails(item: "Cream", quantity: "2 L", paidDay: earlier)
        do {
            _ = try await store.answer(PriceReply(part: milk, amount: "1.234", format: format, details: details))
            XCTFail("Invalid prices cannot partially commit corrections")
        } catch AmountError.precision(_) {}
        let unchanged = try await store.snapshot()
        XCTAssertEqual(unchanged, held)
        let reply = PriceReply(part: milk, amount: "4", format: format, details: details)
        let saved = try await store.answer(reply)
        XCTAssertEqual(saved.purchases.first?.item, "Cream")
        XCTAssertEqual(saved.purchases.first?.quantity, "2 L")
        XCTAssertEqual(saved.purchases.first?.paidDay, earlier)
        XCTAssertEqual(saved.waitingForPrice.map(\.item), ["Bread"])
        XCTAssertEqual(saved.messages.first?.input, input)
        let retry = try await store.answer(reply)
        XCTAssertEqual(retry, saved)
        do {
            _ = try await store.answer(PriceReply(id: reply.id, part: milk, amount: "4", format: format))
            XCTFail("Reusing a receipt ID cannot change the item")
        } catch LedgerError.conflict {}
    }

    func testManualReviewCannotLoseOrMixTypedCurrencies() async throws {
        let store = try LedgerStore(url: location())
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "5", format: format, paidDay: day)
        let first = ChatInput(text: "Paid EUR5 at the deli", day: day, format: format)
        _ = try await store.send(first)
        let held = try await store.review(first.id, items: [.priced(draft)])
        XCTAssertEqual(held.messages.currencyHint(for: held.pending)?.code, "EUR")
        _ = try await store.confirmCurrency(try XCTUnwrap(LedgerCurrency.lookup("EUR")))
        for note in ["Paid USD4 at the deli", "Milk EUR5, Tea USD4"] {
            let input = ChatInput(text: note, day: day, format: format, currency: LedgerCurrency.lookup("EUR"))
            let waiting = try await store.send(input)
            let details = PendingItemDetails(item: "Tea", quantity: nil, paidDay: day)
            do {
                _ = try await store.review(input.id, items: [.manualPending(details)])
                XCTFail("Invalid currencies cannot be persisted via review")
            } catch LedgerError.currency {}
            let current = try await store.snapshot()
            XCTAssertEqual(current, waiting)
        }
    }

    func testFirstDefaultDoesNotRelabelPendingNotesOrRedactedSiblings() async throws {
        let store = try LedgerStore(url: location())
        let first = ChatInput(text: "Paid EUR5 at the deli", day: day, format: format)
        _ = try await store.send(first)
        let details = PendingItemDetails(item: "Toast", quantity: nil, paidDay: day)
        _ = try await store.review(first.id, items: [.manualPending(details)])
        let list = ChatInput(text: "Tea 8 EUR, Milk ?", day: day, format: format)
        let held = try await store.send(list)
        let draft = try XCTUnwrap(held.pending.first)
        let redacted = try await store.eraseDraft(draft).snapshot
        XCTAssertEqual(redacted.messages.last?.input.currencyHint?.code, "EUR")
        let bound = try await store.chooseInitialCurrency(usd)
        XCTAssertEqual(bound.currency, usd)
        XCTAssertEqual(bound.waitingForPrice.count, 2)
        for part in bound.waitingForPrice {
            _ = try await store.answer(PriceReply(part: part, amount: "3", format: format))
        }
        let saved = try await store.snapshot()
        let eur = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        XCTAssertEqual(try saved.totals(on: day), [eur: 600])
    }

    func testExplicitOverrideStillAppliesToUnpricedSiblingsOfConfirmedList() async throws {
        let store = try LedgerStore(url: location())
        let list = ChatInput(text: "Tea 8 EUR, Milk ?", day: day, format: format)
        _ = try await store.send(list)
        let bound = try await store.confirmCurrency(usd, overriding: LedgerCurrency.lookup("EUR"))
        let part = try XCTUnwrap(bound.waitingForPrice.first)
        let saved = try await store.answer(PriceReply(part: part, amount: "3", format: format))
        XCTAssertEqual(try saved.totals(on: day), [usd: 1100])
    }

    func testInvalidPendingDetailsRollBackAllItems() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Dragon fruit", day: day, format: format)
        let initial = try await store.send(input)
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "5", format: format, paidDay: day)
        for invalid in [PendingItemDetails(item: " ", quantity: nil, paidDay: day),
                        PendingItemDetails(item: "Milk", quantity: "x", paidDay: day),
                        PendingItemDetails(item: "Milk", quantity: nil, paidDay: "2026-02-30")] {
            do {
                _ = try await store.review(input.id, items: [.priced(draft), .manualPending(invalid)])
                XCTFail("Invalid pending details must roll back the entire reviewed list")
            } catch is EntryError {}
            let after = try await store.snapshot()
            XCTAssertEqual(after, initial)
        }
    }
}
#endif
