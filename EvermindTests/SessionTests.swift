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
    func testOpenFailureDoesNotProduceAnEmptyLedger() async {
        let session = LedgerSession { throw LedgerError.unavailable }
        await session.load()
        XCTAssertNil(session.snapshot)
        XCTAssertNotNil(session.unavailable)
        XCTAssertFalse(session.isBusy)
    }
}
