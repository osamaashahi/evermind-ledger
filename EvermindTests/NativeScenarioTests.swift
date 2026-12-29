#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

/// Native counterparts to the reference scenarios that need interrupted
/// operations or a second connection to expose the relevant state.
final class NativeScenarioTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let all = SpendingQuery(items: .all)
    private let march = "2026-03-01"

    private func temporaryStore() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("payments.sqlite")
    }

    private func draft(_ item: String, _ amount: String, day: String = "2026-02-28") -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: amount,
                      format: AmountFormat(locale: Locale(identifier: "en_US")), paidDay: day)
    }

    private func firstPurchase(in store: LedgerStore) async throws -> Purchase {
        _ = try await store.submit(draft("Carrots", "280"))
        let confirmed = try await store.confirmCurrency(usd)
        return try XCTUnwrap(confirmed.purchases.first)
    }

    func testUnfinishedRenameAndDateMoveAffectsExactlyBothScopes() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let original = try await firstPurchase(in: store)
        let request = draft("Beans", "250", day: march)
        // Manual edits normally commit as a unit. Seed only their receipt to
        // exercise what the reader does when an edit is still under review.
        try await store.receive(id: request.id, kind: "edit", target: original.revision, draft: request)

        let old = try await store.spending(SpendingQuery(items: .named(["carrot"]), until: march))
        XCTAssertEqual(old.purchases, [original])
        XCTAssertEqual(old.pending, [request])
        XCTAssertEqual(old.totals, [usd: 28_000])
        XCTAssertFalse(old.isComplete)
        let future = try await store.spending(SpendingQuery(items: .named(["beans"]), from: march))
        XCTAssertTrue(future.totals.isEmpty)
        XCTAssertTrue(future.missing.isEmpty)
        XCTAssertEqual(future.pending, [request])
        let both = try await store.spending(SpendingQuery(items: .named(["carrots", "beans"])))
        XCTAssertEqual(both.pending, [request])
        XCTAssertTrue(both.missing.isEmpty)

        // Neither combination of the opposite label and day is affected.
        let priorBeans = try await store.spending(SpendingQuery(items: .named(["beans"]), until: march))
        XCTAssertTrue(priorBeans.pending.isEmpty)
        XCTAssertEqual(priorBeans.missing, ["beans"])
        let laterCarrots = try await store.spending(SpendingQuery(items: .named(["carrots"]), from: march))
        XCTAssertTrue(laterCarrots.pending.isEmpty)
        XCTAssertEqual(laterCarrots.missing, ["carrots"])
    }

    func testUnfinishedVoidUsesItsTargetAndLeavesConfirmedHistoryAvailable() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let original = try await firstPurchase(in: store)
        _ = try await store.submit(draft("Tea", "2", day: march))
        let before = try await store.spending(all)
        try await store.receive(id: UUID(), kind: "void", target: original.revision, draft: nil)
        let affected = try await store.spending(SpendingQuery(items: .named(["carrots"])))
        XCTAssertEqual(affected.unfinishedCount, 1)
        XCTAssertTrue(affected.pending.isEmpty)
        XCTAssertFalse(affected.isComplete)
        XCTAssertEqual(affected.purchases, [original])
        let otherItem = try await store.spending(SpendingQuery(items: .named(["tea"])))
        XCTAssertTrue(otherItem.isComplete)
        let nextDay = try await store.spending(SpendingQuery(items: .all, from: march))
        XCTAssertTrue(nextDay.isComplete)
        XCTAssertEqual(nextDay.totals, [usd: 200])
        let historical = try await store.spending(all, through: before.checkpoint)
        XCTAssertTrue(historical.isComplete)
        XCTAssertEqual(historical.purchases, before.purchases)
        do {
            _ = try await store.setDefaultCurrency(LedgerCurrency(code: "JPY", scale: 0))
            XCTFail("An unfinished void should prevent changing the default")
        } catch LedgerError.conflict {}
    }

    func testFailedCorrectionLeavesNoReceiptOrSuccessorAndCanRetryAfterReopening() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let original = try await firstPurchase(in: store)
        let correction = draft("Beans", "250", day: march)
        let before = try await store.spending(all)
        let observer = try SQLiteDatabase.open(at: file)
        try observer.script("""
            CREATE TRIGGER reject_line BEFORE INSERT ON lines
            BEGIN SELECT RAISE(ABORT, 'synthetic line failure'); END;
            """)
        do {
            _ = try await store.edit(correction, replacing: original)
            XCTFail("An edit without its replacement line must roll back")
        } catch LedgerError.storage(_) {}
        await store.close()
        for table in ["receipts", "revisions", "lines"] {
            XCTAssertEqual(try observer.integer("SELECT count(*) FROM \(table)"), 1)
        }
        try observer.script("DROP TRIGGER reject_line")
        observer.close()
        let reopened = try LedgerStore(url: file)
        let unchanged = try await reopened.spending(all)
        XCTAssertEqual(unchanged, before)
        _ = try await reopened.edit(correction, replacing: original)
        let retried = try await reopened.spending(all)
        XCTAssertEqual(retried.totals, [usd: 25_000])
        XCTAssertEqual(retried.purchases.map(\.item), ["Beans"])
        let source = try await reopened.source(for: XCTUnwrap(retried.purchases.first))
        XCTAssertEqual(source.map(\.draft.id), [correction.id, original.id])
    }

    func testDiscardAndCaptureRemainImmutableThroughDelayedReplay() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let cancelled = draft("Tea", "4")
        _ = try await store.submit(cancelled)
        _ = try await store.discardPending(id: cancelled.id)
        let original = try await firstPurchase(in: store)
        let evidence = try await store.source(for: original)
        await store.close()

        let db = try SQLiteDatabase.open(at: file)
        for table in ["receipts", "revisions", "lines", "discarded"] {
            XCTAssertThrowsError(try db.script("DELETE FROM \(table)"))
        }
        XCTAssertThrowsError(try db.script("UPDATE receipts SET received_ms = 1"))
        XCTAssertThrowsError(try db.script("UPDATE lines SET raw_label = 'Tea'"))
        db.close()

        let reopened = try LedgerStore(url: file)
        _ = try await reopened.submit(cancelled)
        _ = try await reopened.submit(XCTUnwrap(evidence.first?.draft))
        let after = try await reopened.spending(all)
        XCTAssertTrue(after.isComplete)
        XCTAssertEqual(after.purchases, [original])
        let replayedEvidence = try await reopened.source(for: original)
        XCTAssertEqual(replayedEvidence, evidence)
    }

    func testHeldWALReadKeepsSubtotalAndPendingTogetherDuringRecovery() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        _ = try await firstPurchase(in: store)
        let onions = draft("Onions", "340")
        try await store.receive(id: onions.id, kind: "add", target: nil, draft: onions)
        let reader = try SQLiteDatabase.open(at: file)
        defer { reader.close() }
        let totalSQL = "SELECT sum(total_minor) FROM active_purchases"
        let pendingSQL = "SELECT count(*) FROM pending"
        // Deliberately pin a separate read connection across a real store write.
        try reader.script("BEGIN DEFERRED")
        XCTAssertEqual(try reader.integer(totalSQL), 28_000)
        XCTAssertEqual(try reader.integer(pendingSQL), 1)
        _ = try await store.confirmCurrency(usd)
        XCTAssertEqual(try reader.integer(totalSQL), 28_000)
        XCTAssertEqual(try reader.integer(pendingSQL), 1)
        try reader.script("COMMIT")
        XCTAssertEqual(try reader.integer(totalSQL), 62_000)
        XCTAssertEqual(try reader.integer(pendingSQL), 0)
        let live = try await store.spending(all)
        XCTAssertTrue(live.isComplete)
        XCTAssertEqual(live.totals, [usd: 62_000])
    }
}
#endif
