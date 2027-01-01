#if canImport(SQLite3)
import Foundation
import SQLite3
import XCTest
@testable import Evermind

final class StorageTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let yen = LedgerCurrency(code: "JPY", scale: 0)
    private let v10 = LedgerSchema.Migration(version: 10, sql: "CREATE INDEX test_v10 ON revisions(paid_day)")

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

    func testDeleteMixedSaveRemovesAllEvidenceAndRejectsStaleRows() async throws {
        let store = try LedgerStore(url: temporaryStore())
        _ = try await store.submit(draft("Tea", "1"))
        let before = try await store.confirmCurrency(usd)
        let input = ChatInput(text: "Tea 1, Coffee 3, Milk ?", day: "2026-02-01", currency: usd)
        guard case .entries(let parsed) = ConversationParser.journalRoute(input, known: []) else {
            return XCTFail("Expected a mixed list")
        }
        let first = try await store.saveJournalEntries(input, entries: parsed)
        let added = first.purchases.filter { !before.purchases.contains($0) }
        XCTAssertEqual(added.count, 2)
        let (undone, cleaned) = try await store.eraseEntries(added, pending: first.waitingForPrice)
        XCTAssertTrue(cleaned)
        XCTAssertEqual(undone, before)
        let exported = try await store.archive()
        let body = String(decoding: exported, as: UTF8.self)
        XCTAssertFalse(body.contains(input.id.uuidString))
        XCTAssertFalse(body.contains("Milk"))
        XCTAssertFalse(body.contains("Coffee"))
        let copy = try LedgerStore(url: temporaryStore())
        let restored = try await copy.restoreArchive(exported)
        XCTAssertEqual(restored, before)

        let next = try await store.send(ChatInput(text: "Bread 2, Rice ?", currency: usd))
        let bread = try XCTUnwrap(next.purchases.first { $0.item == "Bread" })
        let rice = try XCTUnwrap(next.waitingForPrice.first)
        let priced = try await store.answer(PriceReply(part: rice, amount: "4"))
        do {
            _ = try await store.eraseEntries([bread], pending: [rice])
            XCTFail("An already priced row must block deletion of all siblings")
        } catch LedgerError.conflict {}
        let unchanged = try await store.snapshot()
        XCTAssertEqual(unchanged, priced)
        let corrected = try await store.edit(draft("Bread", "5"), replacing: bread)
        do {
            _ = try await store.eraseEntries([XCTUnwrap(before.purchases.first), bread])
            XCTFail("An edited purchase must block the entire reversal")
        } catch LedgerError.conflict {}
        let stillCorrected = try await store.snapshot()
        XCTAssertEqual(stillCorrected, corrected)
    }

    func testLegacyV7RestoredPurchasesRemainReadableAndFullyErasable() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        _ = try await store.submit(draft("Tea", "3"))
        let initial = try await store.confirmCurrency(usd)
        let original = try XCTUnwrap(initial.purchases.first)
        var revised = draft("Green tea", "4.25")
        revised.quantity = "500 g"
        let edited = try await store.edit(revised, replacing: original)
        let latest = try XCTUnwrap(edited.purchases.first)
        _ = try await store.setDefaultCurrency(yen)
        let removal = UUID()
        let removed = try await store.undo(latest, operationID: removal)
        XCTAssertTrue(removed.purchases.isEmpty)
        let scope = SpendingQuery(items: .all)
        let empty = try await store.spending(scope)
        let question = ChatInput(text: "How much did I spend today?", currency: yen)
        _ = try await store.send(question)
        await store.close()
        // Reproduce the v7 restoration layout without retaining a production
        // path to resurrect a removed purchase.
        let fixture = try SQLiteDatabase.open(at: file)
        let successor = UUID()
        try fixture.transaction {
            try fixture.execute("""
                INSERT INTO receipts
                SELECT ?, 'edit', 3, json_set(draft, '$.id', ?), 1, 'UTC', 'en_US'
                FROM receipts WHERE operation_id=?
                """, [.id(successor), .id(successor), .id(revised.id)])
            try fixture.execute("""
                INSERT INTO revisions
                SELECT 4, ?, payment_id, 3, 1, paid_day, code, scale, total_minor, line_id
                FROM revisions WHERE seq=2
                """, [.id(successor)])
            try fixture.execute("""
                INSERT INTO lines SELECT 4, line_id, raw_label, item_key, amount_minor, quantity_decimal,
                    unit, quoted_minor, price_basis FROM lines WHERE revision=2
                """, [])
        }
        fixture.close()
        let reopened = try LedgerStore(url: file)
        let restored = try await reopened.snapshot()
        XCTAssertEqual(restored.currency, yen)
        XCTAssertEqual(restored.recordedMS, edited.recordedMS)
        XCTAssertEqual(restored.purchases.count, 1)
        let current = try XCTUnwrap(restored.purchases.first)
        XCTAssertEqual(current.id, latest.id)
        XCTAssertEqual(current.lineID, latest.lineID)
        XCTAssertGreaterThan(current.revision, latest.revision)
        XCTAssertEqual(current.quantity, revised.quantity)
        XCTAssertEqual(try restored.totals(on: original.paidDay), [usd: 425])
        let prior = try await reopened.spending(scope, through: empty.checkpoint)
        XCTAssertTrue(prior.purchases.isEmpty)
        let history = try await reopened.source(for: current)
        XCTAssertEqual(history.map(\.purchase), [current, latest, original])
        let data = try await reopened.archive()
        let copy = try LedgerStore(url: temporaryStore())
        // The search key is absent from the source draft. A restoration must
        // preserve it too, or a payment might disappear from filtered totals.
        let archive = try JSONDecoder().decode(JournalArchive.self, from: data)
        var corrupt = archive.rows
        let lastLine = try XCTUnwrap(corrupt["lines"]?.indices.last)
        corrupt["lines"]?[lastLine][3] = .text("different key")
        let altered = try JSONEncoder().encode(JournalArchive(version: archive.version, rows: corrupt))
        do {
            _ = try await copy.restoreArchive(altered)
            XCTFail("A restoration must match the exact removed line")
        } catch LedgerError.storage(_) {}
        let recovered = try await copy.restoreArchive(data)
        XCTAssertEqual(restored, recovered)
        let erased = try await copy.erasePurchase(current)
        XCTAssertTrue(erased.snapshot.purchases.isEmpty)
        let answer = try await copy.answer(for: question.id)
        XCTAssertEqual(answer?.totals, [:])
        let afterErase = try await copy.archive()
        let rows = try JSONDecoder().decode(JournalArchive.self, from: afterErase).rows
        XCTAssertEqual(rows["receipts"]?.count, 0)
        XCTAssertEqual(rows["revisions"]?.count, 0)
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


    // Populate the original format without running the current writer. Include
    // repaired source text, a correction, a void and an interrupted add.
    private func legacyFixture() throws -> URL {
        let file = temporaryStore()
        let db = try SQLiteDatabase.open(at: file, migrations: [])
        defer { db.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func capture(_ input: PurchaseDraft, replacing revision: Int64? = nil) throws {
            let json = String(decoding: try encoder.encode(input), as: UTF8.self)
            try db.insert("INSERT INTO receipts VALUES (?, ?, ?, ?, 1, 'UTC', 'en_US')",
                          [.id(input.id), .text(revision == nil ? "add" : "edit"),
                           revision.map(SQLValue.integer) ?? .null, .text(json)])
        }
        func purchase(_ input: PurchaseDraft, owner: UUID, line: UUID,
                      replacing prior: Int64? = nil) throws {
            let minor = try input.minorUnits(in: usd)
            try capture(input, replacing: prior)
            let seq = try db.insert("""
                INSERT INTO revisions(operation_id, payment_id, replaces, recorded_ms, paid_day,
                                      code, scale, total_minor, line_id)
                VALUES (?, ?, ?, 10, ?, 'USD', 2, ?, ?)
                """, [.id(input.id), .id(owner), prior.map(SQLValue.integer) ?? .null,
                      .text(input.paidDay), .integer(minor), .id(line)])
            try db.insert("""
                INSERT INTO lines(revision, line_id, raw_label, item_key, amount_minor)
                VALUES (?, ?, ?, ?, ?)
                """, [.integer(seq), .id(line), .text(input.item), .text(input.item.lowercased()), .integer(minor)])
        }
        try db.transaction {
            let first = draft("Milk", "2.105")
            try capture(first)
            try db.insert("INSERT INTO discarded VALUES (?, 5)", [.id(first.id)])
            try db.script("INSERT INTO currency VALUES (1, 'USD', 2)")
            let repair = first.correctingPrice("2.10")
            let line = UUID()
            try purchase(repair, owner: repair.id, line: line)
            try purchase(draft("Milk", "3.00"), owner: repair.id, line: line, replacing: 1)
            let other = draft("Tea", "4")
            try purchase(other, owner: other.id, line: UUID())
            let undo = UUID()
            try db.insert("INSERT INTO receipts VALUES (?, 'void', 3, NULL, 2, 'UTC', 'en_US')", [.id(undo)])
            try db.insert("""
                INSERT INTO revisions(operation_id, payment_id, replaces, recorded_ms, paid_day, code, scale)
                VALUES (?, ?, 3, 20, '2026-02-01', 'USD', 2)
                """, [.id(undo), .id(other.id)])
            try capture(draft("Bread", "1.05"))
        }
        return file
    }

    private func history(_ db: SQLiteDatabase) throws -> [String] {
        let receipts = try db.strings("""
            SELECT json_array(operation_id, kind, target, draft, received_ms, time_zone, locale)
            FROM receipts ORDER BY rowid
            """)
        let revisions = try db.strings("""
            SELECT json_array(seq, operation_id, payment_id, replaces, recorded_ms, paid_day,
                              code, scale, total_minor, line_id)
            FROM revisions ORDER BY seq
            """)
        let discarded = try db.strings("SELECT json_array(operation_id, discarded_ms) FROM discarded ORDER BY rowid")
        return try receipts + revisions + discarded + evidence(db)
    }

    func testRealUpgradePreservesHistoryAndPinsPendingPriceUntilFinished() async throws {
        let file = try legacyFixture()
        let old = try SQLiteDatabase.open(at: file, migrations: [])
        let before = try history(old)
        old.close()
        let migrated = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try migrated.integer("PRAGMA user_version"), 9)
        XCTAssertEqual(try history(migrated), before)
        let token = try migrated.strings("SELECT token FROM ledger_identity")
        XCTAssertEqual(token.first?.count, 32)
        migrated.close()

        let store = try LedgerStore(url: file)
        let initial = try await store.snapshot()
        XCTAssertEqual(initial.currency, usd)
        XCTAssertEqual(initial.purchases.map(\.amountMinor), [300])
        XCTAssertEqual(initial.pending.map(\.item), ["Bread"])
        do {
            _ = try await store.setDefaultCurrency(yen)
            XCTFail("Finish an interrupted add before changing currency")
        } catch LedgerError.conflict {}
        let resumed = try await store.confirmCurrency(usd)
        XCTAssertEqual(resumed.purchases.map(\.amountMinor), [105, 300])
        XCTAssertTrue(resumed.pending.isEmpty)
        await store.close()
        let reopened = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try reopened.strings("SELECT token FROM ledger_identity"), token)
        reopened.close()
    }

    func testDefaultCurrencyAffectsOnlyFuturePurchases() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        do {
            _ = try await store.setDefaultCurrency(yen)
            XCTFail("First use requires a priced entry and confirmation")
        } catch LedgerError.currency {}
        let milk = draft("Milk", "2.50")
        _ = try await store.submit(milk)
        let first = try await store.confirmCurrency(usd)
        let original = try XCTUnwrap(first.purchases.first)
        _ = try await store.setDefaultCurrency(yen)
        let tea = try await store.submit(draft("Tea", "200"))
        XCTAssertEqual(tea.purchases.map(\.currency), [yen, usd])
        let replay = try await store.submit(milk)
        XCTAssertEqual(replay, tea)
        let edit = try await store.edit(draft("Milk", "2.15"), replacing: original)
        XCTAssertEqual(edit.currency, yen)
        XCTAssertEqual(edit.purchases.map(\.amountMinor), [215, 200])
        XCTAssertEqual(edit.purchases.map(\.currency), [usd, yen])
        do {
            _ = try await store.setDefaultCurrency(LedgerCurrency(code: "USD", scale: 0))
            XCTFail("Currency scales are immutable")
        } catch LedgerError.currency {}
        await store.close()
        let reopened = try LedgerStore(url: file)
        let persisted = try await reopened.snapshot()
        XCTAssertEqual(persisted, edit)
        let restored = try await reopened.setDefaultCurrency(usd)
        XCTAssertEqual(restored.currency, usd)
        XCTAssertEqual(restored.purchases, edit.purchases)
        await reopened.close()
    }

    func testInterruptedProductionUpgradeRestoresV1AndPermitsRetry() throws {
        let file = try legacyFixture()
        let original = try SQLiteDatabase.open(at: file, migrations: [])
        let before = try history(original)
        let layout = try original.strings("SELECT name FROM sqlite_schema ORDER BY name")
        original.close()
        var injected = false
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, beforeCommit: {
            injected = true
            throw LedgerError.unavailable
        }))
        XCTAssertTrue(injected)
        let restored = try SQLiteDatabase.open(at: file, migrations: [])
        XCTAssertEqual(try restored.integer("PRAGMA user_version"), 1)
        XCTAssertEqual(try restored.strings("SELECT name FROM sqlite_schema ORDER BY name"), layout)
        XCTAssertEqual(try restored.strings("SELECT code FROM currency WHERE singleton=1"), ["USD"])
        XCTAssertEqual(try history(restored), before)
        restored.close()
        let retry = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try retry.integer("PRAGMA user_version"), 9)
        XCTAssertEqual(try history(retry), before)
        retry.close()
    }

    func testRecoveryMigrationRollbackAndLegacyArchive() async throws {
        let file = try legacyFixture()
        let previous = LedgerSchema.migrations.filter { $0.version <= 6 }
        let original = try SQLiteDatabase.open(at: file, migrations: previous)
        let before = try history(original)
        original.close()
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, beforeCommit: { throw LedgerError.unavailable }))
        let old = try SQLiteDatabase.open(at: file, migrations: previous)
        XCTAssertEqual(try old.integer("PRAGMA user_version"), 6)
        XCTAssertEqual(try history(old), before)
        old.close()
        let upgraded = try LedgerStore(url: file)
        let snapshot = try await upgraded.snapshot()
        let archive = try await upgraded.archive()
        let current = try JSONDecoder().decode(JournalArchive.self, from: archive)
        XCTAssertEqual(current.version, 9)
        var legacyRows = current.rows
        legacyRows.removeValue(forKey: "pending_details")
        for version in Int64(6)...7 {
            let legacy = try JSONEncoder().encode(JournalArchive(version: version, rows: legacyRows))
            let copy = try LedgerStore(url: temporaryStore())
            let recovered = try await copy.restoreArchive(legacy)
            XCTAssertEqual(recovered, snapshot)
        }
    }

    func testSyntheticNextUpgradeRollsBackAndRunsOnlyOnce() async throws {
        let file = try await fixture()
        let original = try SQLiteDatabase.open(at: file)
        let before = try history(original)
        original.close()
        let migrations = LedgerSchema.migrations + [v10]
        var injected = false
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, migrations: migrations, beforeCommit: {
            injected = true
            throw LedgerError.unavailable
        }))
        XCTAssertTrue(injected)
        let restored = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try restored.integer("PRAGMA user_version"), 9)
        XCTAssertEqual(try restored.integer("SELECT count(*) FROM sqlite_schema WHERE name='test_v10'"), 0)
        XCTAssertEqual(try history(restored), before)
        restored.close()
        for _ in 0..<2 {
            let upgraded = try SQLiteDatabase.open(at: file, migrations: migrations)
            XCTAssertEqual(try upgraded.integer("PRAGMA user_version"), 10)
            XCTAssertEqual(try upgraded.integer("SELECT count(*) FROM sqlite_schema WHERE name='test_v10'"), 1)
            XCTAssertEqual(try history(upgraded), before)
            upgraded.close()
        }
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file))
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
