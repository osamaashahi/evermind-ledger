#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

private actor SuspendedSuggestion: SuggestionModel {
    private var waiting: CheckedContinuation<V13Prediction, Error>?
    private(set) var calls = 0

    func predict(_ text: String) async throws -> V13Prediction {
        calls += 1
        return try await withCheckedThrowingContinuation { waiting = $0 }
    }

    func finish() {
        waiting?.resume(returning: V13Prediction(ready: true, event: true, readyScore: 0.9664286129248263,
            intent: "purchase", item: .init(start: 21, end: 26), paid: .init(start: 11, end: 15)))
        waiting = nil
    }
}

final class JournalSessionRecoveryTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let eur = LedgerCurrency(code: "EUR", scale: 2)
    private let day = "2026-11-28"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("recovery.sqlite")
    }

    func testFirstDefaultRespectsUnfinishedAndInterruptedForeignNotes() async throws {
        let store = try LedgerStore(url: location())
        let first = ChatInput(text: "Milk EUR 5 on sale", day: day, format: format)
        let second = ChatInput(text: "Tea 7 EUR", day: day, format: format)
        let review = try await store.send(first, standalone: true)
        XCTAssertEqual(review.messages.first?.state, .review)
        try await store.capture(second)
        let setup = try await store.chooseInitialCurrency(usd)
        XCTAssertEqual(setup.messages.map(\.currency), [eur, eur])
        XCTAssertEqual(setup.messages.map(\.state), [.review, .received])
        XCTAssertTrue(setup.purchases.isEmpty)
        let milk = PurchaseDraft(id: UUID(), item: "Milk", amount: "5", format: format, paidDay: day)
        _ = try await store.review(first.id, items: [.priced(milk)])
        let saved = try await store.send(second, standalone: true)
        XCTAssertEqual(saved.currency, usd)
        XCTAssertEqual(try saved.totals(on: day), [eur: 1200])
    }

    func testOldUnpostedCurrencyConflictCanBeRepairedOnceWithoutChangingDefault() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let note = ChatInput(text: "Milk EUR 5 on sale", day: day, format: format)
        _ = try await store.send(note, standalone: true)
        // Simulate the former first-choice logic, which bound every note to USD.
        let old = try SQLiteDatabase.open(at: file)
        try old.script("""
            INSERT INTO currency(code,scale) VALUES('USD',2);
            INSERT INTO default_currency(singleton,code) VALUES(1,'USD');
            UPDATE chat_messages SET bound_code='USD' WHERE bound_code IS NULL;
            """)
        old.close()
        let original = try await store.snapshot()
        let blocked = try XCTUnwrap(original.messages.first)
        XCTAssertEqual(blocked.recoverableCurrency, eur)
        let repaired = try await store.recoverDraftCurrency(blocked)
        XCTAssertTrue(repaired.purchases.isEmpty)
        XCTAssertEqual(repaired.currency, usd)
        XCTAssertEqual(repaired.messages.first?.input, note)
        XCTAssertEqual(repaired.messages.first?.currency, eur)
        let draft = PurchaseDraft(id: UUID(), item: "Milk", amount: "5", format: format, paidDay: day)
        let saved = try await store.review(note.id, items: [.priced(draft)])
        XCTAssertEqual(try saved.totals(on: day), [eur: 500])
        do {
            _ = try await store.recoverDraftCurrency(blocked)
            XCTFail("A stale repair cannot rewrite the currency of a posted payment")
        } catch LedgerError.conflict {}
        let reopened = try await store.snapshot()
        XCTAssertEqual(saved, reopened)
        _ = try await store.archive()
    }

    @MainActor
    private func waitUntil(_ condition: () async -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !(await condition()) {
            guard clock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @MainActor
    func testDeletingAnotherPurchaseDoesNotLoseAnActiveSuggestion() async throws {
        let file = location()
        let model = SuspendedSuggestion()
        addTeardownBlock { await model.finish() }
        let session = LedgerSession(suggestionModel: model, openStore: { try LedgerStore(url: file) })
        await session.load()
        defer { session.lock() }
        try await session.apply(.setDefault(usd))
        let draft = PurchaseDraft(id: UUID(), item: "Bread", amount: "3", format: format, paidDay: day)
        try await session.apply(.add(draft))
        let note = ChatInput(text: "Just spent 4.75 on a latte.", day: day, format: format, currency: usd)
        try await session.apply(.journalDetails(note))
        try await waitUntil { await model.calls == 1 }
        let attempt = try XCTUnwrap(session.snapshot?.messages.first?.suggestionAttempt)
        let purchase = try XCTUnwrap(session.snapshot?.purchases.first)
        try await session.replaceJournal(.erasePurchase(purchase))
        XCTAssertEqual(session.snapshot?.messages.first?.suggestionAttempt, attempt)
        await model.finish()
        try await waitUntil { session.snapshot?.messages.first?.suggestionAttempt == nil }
        let calls = await model.calls
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(session.snapshot?.messages.first?.proposal?.entries.first?.item, "latte")
        XCTAssertEqual(session.snapshot?.purchases, [])
    }

    @MainActor
    func testFailedTimeoutStopsCheckingAndAllowsManualReviewWithoutStartingAgain() async throws {
        let file = location()
        let model = SuspendedSuggestion()
        addTeardownBlock { await model.finish() }
        let session = LedgerSession(suggestionModel: model, timeout: .milliseconds(100),
                                    openStore: { try LedgerStore(url: file) })
        await session.load()
        defer { session.lock() }
        let observer = try SQLiteDatabase.open(at: file)
        defer { observer.close() }
        try observer.script("""
            CREATE TRIGGER simulated_timeout BEFORE UPDATE OF suggestion_attempt ON chat_messages
            WHEN OLD.suggestion_attempt IS NOT NULL AND NEW.suggestion_attempt IS NULL
            BEGIN SELECT RAISE(ABORT,'synthetic failure'); END;
            """)
        let note = ChatInput(text: "Just spent 4.75 on a latte.", day: day, format: format)
        try await session.apply(.journalDetails(note))
        let attempt = try XCTUnwrap(session.snapshot?.messages.first?.suggestionAttempt)
        try await waitUntil { session.suggestionFailed(attempt) }
        try observer.script("DROP TRIGGER simulated_timeout")
        try await session.apply(.setDefault(usd))
        XCTAssertNotNil(session.backgroundFailure)
        XCTAssertTrue(session.suggestionFailed(attempt))
        await model.finish()
        let draft = PurchaseDraft(id: UUID(), item: "Latte", amount: "5", format: format, paidDay: day)
        try await session.apply(.review(note.id, [.priced(draft)]))
        let calls = await model.calls
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(session.suggestionFailed(attempt))
        XCTAssertNil(session.backgroundFailure)
        XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor), [500])
    }
}
#endif
