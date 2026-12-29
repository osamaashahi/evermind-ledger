#if canImport(SQLite3)
import Foundation
import SQLite3
import XCTest
@testable import Evermind

final class StorageTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let v2 = LedgerSchema.Migration(version: 2, sql: "CREATE INDEX test_v2 ON revisions(paid_day)")

    private func temporaryStore() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("payments.sqlite")
    }

    private func draft(_ item: String, _ amount: String, day: String = "2026-02-01",
                       id: UUID = UUID()) -> PurchaseDraft {
        PurchaseDraft(id: id, item: item, amount: amount, format: AmountFormat(locale: Locale(identifier: "en_US")),
                      paidDay: day)
    }

    func testFirstChoiceBindsEveryDraftThroughRestartAndRetry() async throws {
        let file = temporaryStore()
        let initial = try LedgerStore(url: file)
        let milk = draft("Milk", "200")
        let bread = draft("Bread", "100")
        _ = try await initial.submit(milk)
        _ = try await initial.submit(bread)
        await initial.close()

        let store = try LedgerStore(url: file)
        let pending = try await store.submit(milk)
        XCTAssertNil(pending.currency)
        XCTAssertEqual(pending.pending, [milk, bread])
        XCTAssertTrue(pending.purchases.isEmpty)
        async let first = store.confirmCurrency(usd)
        async let repeatTap = store.confirmCurrency(usd)
        let (selected, replay) = try await (first, repeatTap)
        XCTAssertEqual(selected, replay)
        XCTAssertEqual(selected.currency, usd)
        XCTAssertEqual(selected.purchases.map(\.amountMinor), [10_000, 20_000])
        XCTAssertTrue(selected.pending.isEmpty)
        let retry = try await store.submit(bread)
        XCTAssertEqual(retry, selected)
        do {
            _ = try await store.submit(draft("Bread", "900", id: bread.id))
            XCTFail("Reusing a send ID for another amount must fail")
        } catch LedgerError.conflict {}
        let distinct = try await store.submit(draft("Bread", "100"))
        XCTAssertEqual(distinct.purchases.count, 3)
        await store.close()
        let final = try LedgerStore(url: file)
        let restored = try await final.snapshot()
        XCTAssertEqual(restored, distinct)
        await final.close()
    }

    func testInvalidScaleRollsBackEarlierPricesAndAllowsDiscard() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let first = draft("Coffee", "10")
        let second = draft("Tea", "2.005")
        _ = try await store.submit(first)
        let before = try await store.submit(second)
        do {
            _ = try await store.confirmCurrency(usd)
            XCTFail("Excess precision should prevent the entire choice")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Use at most 2 decimal places for USD.")
        }
        let after = try await store.snapshot()
        XCTAssertEqual(before, after)
        _ = try await store.discardPending(id: second.id)
        _ = try await store.discardPending(id: second.id)
        let confirmed = try await store.confirmCurrency(usd)
        XCTAssertEqual(confirmed.purchases.map(\.id), [first.id])
        XCTAssertTrue(confirmed.pending.isEmpty)
        await store.close()
    }

    func testPriceRepairAtFirstChoiceIsAtomicAndIdempotent() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let original = draft("Tea", "2.005")
        let pending = try await store.submit(original)
        do {
            _ = try await store.confirmCurrency(usd, prices: [original.id: "0"])
            XCTFail("An invalid correction must keep the original pending draft")
        } catch {
            let snapshot = try await store.snapshot()
            XCTAssertEqual(snapshot, pending)
        }
        let saved = try await store.confirmCurrency(usd, prices: [original.id: "2.05"])
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [205])
        XCTAssertTrue(saved.pending.isEmpty)
        let replay = try await store.confirmCurrency(usd, prices: [original.id: "2.05"])
        XCTAssertEqual(saved, replay)
        let late = try await store.submit(original)
        XCTAssertEqual(saved, late)
    }

    func testStableLineThroughCorrectionsAndVoid() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let source = draft("Carrots", "280")
        _ = try await store.submit(source)
        let first = try await store.confirmCurrency(usd)
        let original = try XCTUnwrap(first.purchases.first)
        let replacement = draft("Carrots", "250", day: "2026-03-02")
        let changed = try await store.edit(replacement, replacing: original)
        let replayed = try await store.edit(replacement, replacing: original)
        XCTAssertEqual(replayed, changed)
        let current = try XCTUnwrap(changed.purchases.first)
        XCTAssertEqual(current.id, original.id)
        XCTAssertEqual(current.lineID, original.lineID)
        XCTAssertGreaterThan(current.revision, original.revision)
        XCTAssertEqual(current.amountMinor, 25_000)
        XCTAssertEqual(current.paidDay, "2026-03-02")
        do {
            _ = try await store.edit(draft("Carrots", "300"), replacing: original)
            XCTFail("A stale editor cannot replace a newer revision")
        } catch LedgerError.conflict {}
        let operation = UUID()
        _ = try await store.undo(current, operationID: operation)
        let afterUndo = try await store.undo(current, operationID: operation)
        XCTAssertTrue(afterUndo.purchases.isEmpty)
        await store.close()

        let db = try SQLiteDatabase.open(at: file)
        defer { db.close() }
        XCTAssertEqual(try db.strings("SELECT operation_id FROM revisions ORDER BY seq"),
                       [source.id.uuidString, replacement.id.uuidString, operation.uuidString])
        XCTAssertEqual(try db.integer("SELECT count(*) FROM lines"), 2)
        XCTAssertEqual(try db.integer("SELECT count(*) FROM active_purchases"), 0)
    }

    func testFailureBetweenHeaderAndChildPreservesOriginalDraft() async throws {
        let file = temporaryStore()
        let db = try SQLiteDatabase.open(at: file)
        try db.script("""
            CREATE TRIGGER interrupt_line BEFORE INSERT ON lines
            BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END;
            """)
        db.close()
        let store = try LedgerStore(url: file)
        let milk = draft("Milk", "2")
        let pending = try await store.submit(milk)
        do {
            _ = try await store.confirmCurrency(usd)
            XCTFail("The child insert should fail")
        } catch LedgerError.storage(_) {}
        await store.close()

        let check = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try check.integer("SELECT count(*) FROM revisions"), 0)
        XCTAssertEqual(try check.integer("SELECT count(*) FROM lines"), 0)
        try check.script("DROP TRIGGER interrupt_line")
        check.close()
        let resumed = try LedgerStore(url: file)
        let recovered = try await resumed.snapshot()
        XCTAssertEqual(recovered, pending)
        let saved = try await resumed.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.id), [milk.id])
        await resumed.close()
    }

    private func fixture() async throws -> URL {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        _ = try await store.submit(draft("🥛 Milk", "2.15"))
        let initial = try await store.confirmCurrency(usd)
        let first = try XCTUnwrap(initial.purchases.first)
        _ = try await store.edit(draft("Milk", "3.50"), replacing: first)
        await store.close()
        return file
    }

    private func evidence(_ db: SQLiteDatabase) throws -> [String] {
        try db.strings("""
            SELECT json_array(r.seq, r.payment_id, r.replaces, r.code, r.scale, r.total_minor, r.paid_day,
                              l.line_id, l.amount_minor, l.raw_label, m.operation_id, m.draft)
            FROM revisions r JOIN lines l ON l.revision = r.seq
            JOIN receipts m ON m.operation_id = r.operation_id ORDER BY r.seq
            """)
    }

    func testSyntheticUpgradeRunsOnceAcrossReopens() async throws {
        let file = try await fixture()
        let original = try SQLiteDatabase.open(at: file)
        let before = try evidence(original)
        XCTAssertEqual(before.count, 2)
        original.close()
        // The test index is deliberately created without IF NOT EXISTS.
        for _ in 0..<2 {
            let upgraded = try SQLiteDatabase.open(at: file, migrations: [v2])
            XCTAssertEqual(try upgraded.integer("PRAGMA user_version"), 2)
            XCTAssertEqual(try upgraded.integer("SELECT count(*) FROM sqlite_schema WHERE name='test_v2'"), 1)
            XCTAssertEqual(try evidence(upgraded), before)
            upgraded.close()
        }
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file))
    }

    func testInterruptedUpgradeRollsBackDDLRowsAndVersion() async throws {
        let file = try await fixture()
        let original = try SQLiteDatabase.open(at: file)
        let before = try evidence(original)
        let layout = try original.strings("SELECT name FROM sqlite_schema ORDER BY name")
        original.close()
        var injected = false
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, migrations: [v2], beforeCommit: {
            injected = true
            throw LedgerError.unavailable
        }))
        XCTAssertTrue(injected)
        let restored = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try restored.integer("PRAGMA user_version"), 1)
        XCTAssertEqual(try restored.strings("SELECT name FROM sqlite_schema ORDER BY name"), layout)
        XCTAssertEqual(try evidence(restored), before)
        restored.close()
        let retry = try SQLiteDatabase.open(at: file, migrations: [v2])
        XCTAssertEqual(try retry.integer("PRAGMA user_version"), 2)
        XCTAssertEqual(try evidence(retry), before)
        retry.close()
    }

    func testVersionOneAloneCannotAuthorizeOpeningAPrototype() throws {
        let file = temporaryStore()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var foreign: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &foreign), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(foreign, "CREATE TABLE messages(id TEXT); PRAGMA user_version=1;",
                                    nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(foreign)
        let bytes = try Data(contentsOf: file)
        XCTAssertThrowsError(try LedgerStore(url: file))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path + "-wal"))
    }

    #if os(iOS) && !targetEnvironment(simulator)
    func testCompleteFileProtectionAndBackupExclusionAcrossRecreation() async throws {
        let file = try await fixture()
        for _ in 0..<2 {
            let store = try LedgerStore(url: file)
            for suffix in ["", "-wal", "-shm"] {
                let location = URL(fileURLWithPath: file.path + suffix)
                let flags = try FileManager.default.attributesOfItem(atPath: location.path)
                XCTAssertEqual(flags[.protectionKey] as? FileProtectionType, .complete)
                XCTAssertEqual(try location.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup,
                               true)
            }
            await store.close()
        }
    }
    #endif
}
#endif
