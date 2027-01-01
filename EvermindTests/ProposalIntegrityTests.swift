#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ProposalIntegrityTests: XCTestCase {
    private let day = "2026-02-01"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let jpy = LedgerCurrency(code: "JPY", scale: 0)

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("proposal.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    private func assertRejected(_ proposal: ExpenseProposal, by store: LedgerStore,
                                file: StaticString = #filePath, line: UInt = #line) async throws {
        let before = try await store.snapshot()
        do {
            _ = try await store.confirmProposal(proposal)
            XCTFail("Only the current draft can be confirmed", file: file, line: line)
        } catch LedgerError.conflict {}
        let after = try await store.snapshot()
        XCTAssertEqual(before, after, file: file, line: line)
    }

    func testDismissalAndManualCorrectionInvalidateTheProposedPrice() async throws {
        let store = try LedgerStore(url: location())
        let first = try await store.send(input("Paid 8 for coffee"))
        let discarded = try XCTUnwrap(first.messages.last?.proposal)
        _ = try await store.discardMessage(discarded.id)
        try await assertRejected(discarded, by: store)

        let second = try await store.send(input("Paid 8 for coffee"))
        let edited = try XCTUnwrap(second.messages.last?.proposal)
        let correction = PurchaseDraft(id: UUID(), item: "coffee", amount: "6", format: format, paidDay: day)
        _ = try await store.review(edited.id, items: [.priced(correction)])
        try await assertRejected(edited, by: store)
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [600])
    }

    func testMatchingMessageIDAloneCannotAuthorizeDifferentEntries() async throws {
        let store = try LedgerStore(url: location())
        let snapshot = try await store.send(input("I paid 5 for tea"))
        let original = try XCTUnwrap(snapshot.messages.last?.proposal)
        let entries = try XCTUnwrap(ExpenseSuggestion.entries(for: input("I paid 9 for tea")))
        let altered = ExpenseProposal(id: original.id, day: day, currency: nil, format: format, entries: entries)
        try await assertRejected(altered, by: store)
    }

    func testConflictingCurrencyHintsCannotMergeIntoFirstSave() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Tea 1 USD"))
        let review = try await store.send(input("bus pass 4 EUR"))
        let proposed = try XCTUnwrap(review.messages.last?.proposal)
        do {
            _ = try await store.confirmProposal(proposed)
            XCTFail("An existing currency hint must not silently override a second currency")
        } catch LedgerError.currency {}
        let unchanged = try await store.snapshot()
        XCTAssertEqual(unchanged, review)
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.item), ["Tea"])
        XCTAssertEqual(saved.messages.last?.state, .review)
        let rebound = try XCTUnwrap(saved.messages.last?.proposal)
        XCTAssertEqual(rebound.currency?.code, "EUR")
        try await assertRejected(proposed, by: store)
        let recorded = try await store.confirmProposal(rebound)
        XCTAssertEqual(recorded.currency, usd)
        XCTAssertEqual(recorded.purchases.first?.currency.code, "EUR")
    }

    func testFirstCurrencyInvalidatesOldPreviewAndLaterDefaultOnlyAffectsNewEntries() async throws {
        let store = try LedgerStore(url: location())
        let initial = try await store.send(input("I bought a bus pass for 8.50"))
        let unbound = try XCTUnwrap(initial.messages.first?.proposal)
        XCTAssertNil(unbound.currency)
        _ = try await store.send(input("Tea 1"))
        let updated = try await store.confirmCurrency(usd)
        try await assertRejected(unbound, by: store)
        let bound = try XCTUnwrap(updated.messages.first?.proposal)
        XCTAssertEqual(bound.currency, usd)
        _ = try await store.setDefaultCurrency(jpy)
        let saved = try await store.confirmProposal(bound)
        XCTAssertEqual(saved.currency, jpy)
        XCTAssertEqual(try saved.totals(on: day), [usd: 950])
        let future = try await store.send(input("Soda 200", jpy))
        XCTAssertEqual(try future.totals(on: day), [usd: 950, jpy: 200])
    }

    func testSecondLineFailureRollsBackAndRetryCanSaveOnlyOnce() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        _ = try await store.send(input("Tea 1"))
        _ = try await store.confirmCurrency(usd)
        let review = try await store.send(input("Bought milk for 220 and bread for 150", usd))
        let proposal = try XCTUnwrap(review.messages.last?.proposal)
        let observer = try SQLiteDatabase.open(at: file)
        try observer.script("""
            CREATE TRIGGER fail_second BEFORE INSERT ON lines WHEN NEW.raw_label='bread'
            BEGIN SELECT RAISE(ABORT,'synthetic second line failure'); END;
            """)
        do {
            _ = try await store.confirmProposal(proposal)
            XCTFail("The synthetic failure should interrupt confirmation")
        } catch LedgerError.storage(_) {}
        let afterFailure = try await store.snapshot()
        XCTAssertEqual(afterFailure, review)
        XCTAssertEqual(try observer.integer("SELECT count(*) FROM receipts"), 1)
        try observer.script("DROP TRIGGER fail_second")
        observer.close()

        let saved = try await store.confirmProposal(proposal)
        XCTAssertEqual(saved.messages.last?.parts.map(\.item), ["milk", "bread"])
        XCTAssertEqual(try saved.totals(on: day), [usd: 37_100])
        try await assertRejected(proposal, by: store)
    }

    func testEditingAPriceKeepsTheExplicitFirstCurrencyHint() async throws {
        let store = try LedgerStore(url: location())
        let euro = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        let first = input("bus pass 4 EUR")
        _ = try await store.send(first)
        let corrected = PurchaseDraft(id: UUID(), item: "bus pass", amount: "5", format: format, paidDay: day)
        let held = try await store.review(first.id, items: [.priced(corrected)])
        XCTAssertNil(held.messages.first?.parts.first?.evidence)
        XCTAssertEqual(held.messages.currencyHint(for: held.pending), euro)
        let second = input("train ticket 6 USD")
        _ = try await store.send(second)
        let conflict = PurchaseDraft(id: UUID(), item: "train ticket", amount: "7", format: format, paidDay: day)
        do {
            _ = try await store.review(second.id, items: [.priced(conflict)])
            XCTFail("Manual review cannot combine two different typed codes")
        } catch LedgerError.currency {}
        do {
            _ = try await store.confirmCurrency(usd)
            XCTFail("Changing the price must not waive the currency check")
        } catch LedgerError.currency {}
        let result = try await store.confirmCurrency(euro)
        XCTAssertEqual(result.purchases.map(\.amountMinor), [500])
        XCTAssertEqual(result.purchases.first?.currency, euro)
    }

    func testEditingOnePriceKeepsAnUnpricedSiblingOnlyOnce() async throws {
        let store = try LedgerStore(url: location())
        let first = input("Paid 200 for milk and bought bread too.")
        let held = try await store.send(first)
        let bread = try XCTUnwrap(held.messages.first?.proposal?.entries.last)
        let draft = PurchaseDraft(id: UUID(), item: "milk", amount: "220", format: format, paidDay: day)
        do {
            _ = try await store.review(first.id, items: [.priced(draft), .unpriced(bread), .unpriced(bread)])
            XCTFail("A source line cannot create two open prices")
        } catch LedgerError.conflict {}
        _ = try await store.review(first.id, items: [.priced(draft), .unpriced(bread)])
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [22_000])
        XCTAssertEqual(saved.waitingForPrice.compactMap(\.evidence), [bread])
        let part = try XCTUnwrap(saved.waitingForPrice.first)
        let settled = try await store.answer(PriceReply(part: part, amount: "150", format: format))
        XCTAssertEqual(try settled.totals(on: day), [usd: 37_000])
    }

    func testAmbiguousShorthandCannotBecomeAnExplicitSaveEvenWithAMatchingName() {
        for item in ["two coffees", "Sam owes", "cash withdrawal", "their dinner", "some books"] {
            let request = input("\(item) 8", usd)
            XCTAssertEqual(ConversationParser.parse(request, known: [ItemName.key(item)]), .review, item)
            XCTAssertNil(ConversationParser.suggestedEntry(request), item)
        }
    }
}
#endif
