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
        _ = try await store.review(edited.id, drafts: [correction])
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
        XCTAssertNil(saved.messages.last?.proposal)
        try await assertRejected(proposed, by: store)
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
}
#endif
