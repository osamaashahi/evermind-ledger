import Foundation
import XCTest
@testable import Evermind

/// Exercise lock notifications at the state boundary. Actual encryption and
/// file accessibility while locked must be checked on a physical phone.
final class SessionTests: XCTestCase {
    private func location() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appendingPathComponent("qa.sqlite")
    }

    @MainActor
    func testLockReopenAndDelayedRetryKeepOneExpense() async throws {
        let file = location()
        let session = LedgerSession { try LedgerStore(url: file) }
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "50",
                                  format: AmountFormat(), paidDay: "2026-03-11")
        await session.load()
        try await session.apply(.add(draft))
        session.lock()
        XCTAssertNil(session.snapshot)
        XCTAssertNotNil(session.unavailable)
        do {
            try await session.apply(.add(draft))
            XCTFail("Locked data must be unavailable")
        } catch LedgerError.unavailable {}
        await session.load()
        XCTAssertNil(session.unavailable)
        XCTAssertEqual(session.snapshot?.pending, [draft])
        let currency = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        try await session.apply(.confirm(currency))
        session.lock()
        await session.load()
        try await session.apply(.add(draft))
        let snapshot = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(snapshot.currency, currency)
        XCTAssertEqual(snapshot.purchases.map(\.id), [draft.id])
        XCTAssertEqual(try snapshot.totals(on: draft.paidDay), [currency: 5_000])
        session.lock()
    }

    @MainActor
    func testOnlyFullReplacementAndLockChangeJournalIdentity() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let session = LedgerSession { store }
        await session.load()
        let identity = session.journalIdentity
        let before = session.generation
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "50",
                                  format: AmountFormat(), paidDay: "2026-03-11")
        try await session.apply(.add(draft))
        try await session.replaceJournal(.eraseDraft(draft))
        XCTAssertEqual(session.journalIdentity, identity)
        XCTAssertGreaterThan(session.generation, before)
        XCTAssertTrue(session.snapshot?.pending.isEmpty == true)
        try await session.apply(.send(ChatInput(text: "Sam paid 5 for dinner")))
        let review = try XCTUnwrap(session.snapshot?.messages.first)
        try await session.replaceJournal(.eraseReview(review))
        XCTAssertEqual(session.journalIdentity, identity)
        XCTAssertTrue(session.snapshot?.messages.isEmpty == true)
        try await session.apply(.send(ChatInput(text: "Rice ?")))
        let part = try XCTUnwrap(session.snapshot?.waitingForPrice.first)
        try await session.replaceJournal(.eraseEntries([], pending: [part]))
        XCTAssertEqual(session.journalIdentity, identity)
        XCTAssertTrue(session.snapshot?.messages.isEmpty == true)
        try await session.apply(.add(draft))
        try await session.apply(.confirm(XCTUnwrap(LedgerCurrency.lookup("EUR"))))
        let fresh = try XCTUnwrap(session.snapshot?.purchases.first)
        let saved = try await store.archive()
        try await session.replaceJournal(.erasePurchase(fresh))
        XCTAssertEqual(session.journalIdentity, identity)
        XCTAssertTrue(session.snapshot?.purchases.isEmpty == true)
        XCTAssertTrue(session.snapshot?.editHistory.isEmpty == true)
        try await session.replaceJournal(.erase)
        XCTAssertEqual(session.journalIdentity, identity + 1)
        try await session.replaceJournal(.restore(saved))
        XCTAssertEqual(session.journalIdentity, identity + 2)
        XCTAssertEqual(session.snapshot?.purchases, [fresh])
        session.lock()
        XCTAssertEqual(session.journalIdentity, identity + 3)
    }

    @MainActor
    func testOpenFailureDoesNotProduceAnEmptyLedger() async {
        let session = LedgerSession { throw LedgerError.unavailable }
        await session.load()
        XCTAssertNil(session.snapshot)
        XCTAssertNotNil(session.unavailable)
        XCTAssertFalse(session.isBusy)
    }
}
