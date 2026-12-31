#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class RecallScaleTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let eur = LedgerCurrency(code: "EUR", scale: 2)

    /// A single transaction avoids loading 10,000 successive UI snapshots.
    /// All production constraints, including currency changes, remain active.
    private func seed(_ file: URL) throws -> [Purchase] {
        let db = try SQLiteDatabase.open(at: file, migrations: LedgerSchema.migrations)
        defer { db.close() }
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let names = ["milk", "milk powder", "coffee", "tea", "iced tea"]
        var expected: [Purchase] = []
        try db.transaction {
            try db.script("""
                INSERT INTO currency(code, scale) VALUES ('USD', 2), ('EUR', 2);
                INSERT INTO default_currency(singleton, code) VALUES (1, 'USD');
                """)
            for index in 0..<10_000 {
                if index == 5_000 {
                    try db.script("UPDATE default_currency SET code = 'EUR' WHERE singleton = 1")
                }
                let currency = index < 5_000 ? usd : eur
                let item = names[index % names.count]
                let day = index % 28 + 1
                let date = String(format: "2026-02-%02d", day)
                let whole = index % 23 + 1
                let cents = index % 9
                let minor = Int64(whole * 100 + cents)
                let draft = PurchaseDraft(id: UUID(), item: item, amount: "\(whole).0\(cents)",
                                          format: format, paidDay: date)
                let lineID = UUID()
                let payment = SQLValue.text(draft.id.uuidString)
                let line = SQLValue.text(lineID.uuidString)
                let timestamp = SQLValue.integer(1_772_582_400_000 + Int64(index))
                let json = String(decoding: try encoder.encode(draft), as: UTF8.self)
                try db.insert("""
                    INSERT INTO receipts(operation_id, kind, draft, received_ms, time_zone, locale)
                    VALUES (?, 'add', ?, ?, 'UTC', 'en_US')
                    """, [payment, .text(json), timestamp])
                let revision = try db.insert("""
                    INSERT INTO revisions(operation_id, payment_id, recorded_ms, paid_day,
                                          code, scale, total_minor, line_id)
                    VALUES (?, ?, ?, ?, ?, 2, ?, ?)
                    """, [payment, payment, timestamp, .text(date), .text(currency.code), .integer(minor), line])
                try db.insert("""
                    INSERT INTO lines(revision, line_id, raw_label, item_key, amount_minor)
                    VALUES (?, ?, ?, ?, ?)
                    """, [.integer(revision), line, .text(item), .text(item), .integer(minor)])

                // Select the expected operands from generated inputs only.
                if (9...11).contains(day), item == "milk" || item == "tea" {
                    expected.append(Purchase(id: draft.id, lineID: lineID, revision: Int64(index + 1),
                                             item: item, amountMinor: minor, currency: currency, paidDay: date))
                }
            }
        }
        XCTAssertEqual(try db.integer("SELECT count(*) FROM revisions"), 10_000)
        return expected
    }

    func testTenThousandPurchasesReturnEveryMatchingRevisionAfterReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("payments.sqlite")
        let expected = try seed(file)
        XCTAssertEqual(expected.count, 429)
        let store = try LedgerStore(url: file)
        let query = SpendingQuery(items: .named(["Milk", "Tea"]), from: "2026-02-09", until: "2026-02-12")
        let report = try await store.spending(query)

        XCTAssertTrue(report.isComplete)
        XCTAssertTrue(report.missing.isEmpty)
        XCTAssertTrue(report.pending.isEmpty)
        XCTAssertEqual(report.totals, [usd: 257_457, eur: 259_851])
        let purchases = report.purchases.sorted { $0.revision < $1.revision }
        XCTAssertEqual(purchases.count, expected.count)
        for (actual, wanted) in zip(purchases, expected) {
            XCTAssertEqual(actual, wanted)
        }
        // Exercise the source viewer on both sides of the currency change.
        for purchase in [try XCTUnwrap(expected.first), try XCTUnwrap(expected.last)] {
            let trail = try await store.source(for: purchase)
            XCTAssertEqual(trail.map(\.purchase), [purchase])
            XCTAssertEqual(trail.first?.draft.id, purchase.id)
            let draft = try XCTUnwrap(trail.first?.draft)
            XCTAssertEqual(try draft.minorUnits(in: purchase.currency), purchase.amountMinor)
        }
        // Reuse the same fixture to cover the bulk source checks on restore.
        let backup = try await store.archive()
        await store.close()
        let other = try LedgerStore(url: folder.appendingPathComponent("restored.sqlite"))
        let restored = try await other.restoreArchive(backup)
        XCTAssertEqual(restored.purchases.count, 10_000)
        let replay = try await other.spending(query)
        XCTAssertEqual(replay, report)
        await other.close()
    }
}
#endif
