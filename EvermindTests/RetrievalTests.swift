#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class RetrievalTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let yen = LedgerCurrency(code: "JPY", scale: 0)
    private let all = SpendingQuery(items: .all)

    private func temporaryStore() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("payments.sqlite")
    }

    private func draft(_ item: String, _ amount: String, day: String = "2026-02-01") -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: amount,
                      format: AmountFormat(locale: Locale(identifier: "en_US")), paidDay: day)
    }

    func testBothRequestedItemsAndExactSourcesSurviveEqualPricesAndRepeatedNames() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let onions = draft("Onions", "340")
        let carrots = draft("Carrots", "280")
        _ = try await store.submit(onions)
        _ = try await store.confirmCurrency(usd)
        _ = try await store.submit(carrots)
        _ = try await store.submit(draft("Flour", "280"))
        _ = try await store.submit(carrots)

        let query = SpendingQuery(items: .named(["onion", "CARROTS", "onions", "carrot"]))
        let answer = try await store.spending(query)
        XCTAssertTrue(answer.isComplete)
        XCTAssertEqual(answer.totals, [usd: 62_000])
        XCTAssertEqual(answer.purchases.count, 2)
        for input in [onions, carrots] {
            let row = try XCTUnwrap(answer.purchases.first { $0.id == input.id })
            XCTAssertEqual(row.amountMinor, input.id == onions.id ? 34_000 : 28_000)
            let source = try await store.source(for: row)
            XCTAssertEqual(source.map(\.draft), [input])
            XCTAssertEqual(source.map(\.purchase), [row])
            XCTAssertGreaterThan(try XCTUnwrap(source.first).receivedMS, 0)
        }

        // A new purchase can have the same price and item as an earlier one.
        let second = draft("Carrot", "280")
        _ = try await store.submit(second)
        let expanded = try await store.spending(SpendingQuery(items: .named(["onions", "carrots"])))
        XCTAssertEqual(expanded.totals, [usd: 90_000])
        XCTAssertEqual(Set(expanded.purchases.map(\.id)), Set([onions.id, carrots.id, second.id]))
    }

    func testExactNamesNormalizeCaseWhitespaceAndUnicodeWithoutGuessingIdentity() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let coffee = draft("Cafe\u{301}   beans", "1.05")
        let glass = draft("Glass", "2")
        let literal = draft("Tom's 50%_off", "4")
        for input in [coffee, glass, literal, draft("Glasses", "3"), draft("Tom's 50x_off", "9")] {
            _ = try await store.submit(input)
        }
        _ = try await store.confirmCurrency(usd)
        let report = try await store.spending(SpendingQuery(items: .named(["  CAFÉ BEANS ", "glass", "Tom's 50%_off"])))
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.totals, [usd: 705])
        XCTAssertEqual(Set(report.purchases.map(\.id)), Set([coffee.id, glass.id, literal.id]))
        let absent = try await store.spending(SpendingQuery(items: .named(["' OR 1=1 --"])))
        XCTAssertTrue(absent.purchases.isEmpty)
        XCTAssertFalse(absent.isComplete)
    }

    func testMissingNamesRemainVisibleAndNeverBroadenToAllPurchases() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let empty = try await store.spending(all)
        XCTAssertTrue(empty.isComplete)
        XCTAssertTrue(empty.totals.isEmpty)
        _ = try await store.submit(draft("Milk", "2"))
        _ = try await store.submit(draft("Milk powder", "4"))
        _ = try await store.confirmCurrency(usd)
        let partial = try await store.spending(SpendingQuery(items: .named(["milk", "bread"])))
        XCTAssertFalse(partial.isComplete)
        XCTAssertEqual(partial.totals, [usd: 200])
        XCTAssertEqual(partial.missing, ["bread"])
        let absent = try await store.spending(SpendingQuery(items: .named(["bread"])))
        XCTAssertFalse(absent.isComplete)
        XCTAssertEqual(absent.missing, ["bread"])
        XCTAssertTrue(absent.purchases.isEmpty)
        XCTAssertTrue(absent.totals.isEmpty)
    }

    func testInvalidSelectionsAndDatesFailBeforeReturningAnyAmounts() async throws {
        let store = try LedgerStore(url: temporaryStore())
        _ = try await store.submit(draft("Rice", "5"))
        _ = try await store.confirmCurrency(usd)
        let invalid: [(SpendingQuery, SpendingError)] = [
            (SpendingQuery(items: .named([])), .emptySelection),
            (SpendingQuery(items: .named([" "])), .emptySelection),
            (SpendingQuery(items: .named(["rice", ""])), .emptySelection),
            (SpendingQuery(items: .all, from: "2026-02-29"), .invalidRange),
            (SpendingQuery(items: .all, until: "2026-2-02"), .invalidRange),
            (SpendingQuery(items: .all, from: "2026-03-01", until: "2026-02-01"), .invalidRange),
            (SpendingQuery(items: .all, from: "2026-02-01", until: "2026-02-01"), .invalidRange)
        ]
        for (query, expectedError) in invalid {
            do {
                _ = try await store.spending(query)
                XCTFail("Invalid query returned a report: \(query)")
            } catch let error as SpendingError {
                XCTAssertEqual(error, expectedError)
            }
        }
        let valid = try await store.spending(all)
        XCTAssertEqual(valid.totals, [usd: 500])
    }

    func testDateAndItemFiltersUseLatestRevisionAndHistoryRemainsInspectable() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let original = draft("Carrots", "280", day: "2026-02-28")
        let correction = draft("Carrots", "250", day: "2026-02-28")
        let moved = draft("Beans", "250", day: "2026-03-01")
        let february = SpendingQuery(items: .named(["carrots"]), from: "2026-02-01", until: "2026-03-01")
        _ = try await store.submit(original)
        _ = try await store.confirmCurrency(usd)
        let first = try await store.spending(february)
        let old = try XCTUnwrap(first.purchases.first)
        _ = try await store.edit(correction, replacing: old)
        let edited = try await store.spending(february)
        let corrected = try XCTUnwrap(edited.purchases.first)
        XCTAssertEqual(edited.totals, [usd: 25_000])
        _ = try await store.edit(moved, replacing: corrected)
        let afterMove = try await store.spending(SpendingQuery(items: .all, until: "2026-03-01"))
        XCTAssertTrue(afterMove.purchases.isEmpty)
        let carrots = try await store.spending(SpendingQuery(items: .named(["carrots"])))
        XCTAssertTrue(carrots.totals.isEmpty)
        XCTAssertFalse(carrots.isComplete)
        let march = try await store.spending(SpendingQuery(items: .named(["beans"]), from: "2026-03-01"))
        let latest = try XCTUnwrap(march.purchases.first)
        XCTAssertEqual(latest.lineID, old.lineID)
        XCTAssertEqual(latest.id, original.id)
        XCTAssertEqual(march.totals, [usd: 25_000])
        _ = try await store.undo(latest, operationID: UUID())
        await store.close()

        let reopened = try LedgerStore(url: file)
        let current = try await reopened.spending(all)
        XCTAssertTrue(current.purchases.isEmpty)
        let initial = try await reopened.spending(february, through: first.checkpoint)
        XCTAssertTrue(initial.isHistorical)
        XCTAssertEqual(initial.totals, [usd: 28_000])
        XCTAssertEqual(initial.purchases, [old])
        let intermediate = try await reopened.spending(february, through: edited.checkpoint)
        XCTAssertEqual(intermediate.purchases, [corrected])
        let trail = try await reopened.source(for: latest)
        XCTAssertEqual(trail.map(\.purchase), [latest, corrected, old])
        XCTAssertEqual(trail.map(\.draft), [moved, correction, original])
        let earlier = try await reopened.source(for: old)
        XCTAssertEqual(earlier.map(\.draft), [original])
    }

    func testForeignCheckpointWithSameSequenceCannotSelectAnotherLedger() async throws {
        let first = try LedgerStore(url: temporaryStore())
        let other = try LedgerStore(url: temporaryStore())
        for store in [first, other] {
            _ = try await store.submit(draft("Tea", "3"))
            _ = try await store.confirmCurrency(usd)
        }
        let report = try await first.spending(all)
        do {
            _ = try await other.spending(all, through: report.checkpoint)
            XCTFail("A checkpoint only belongs to the ledger that issued it")
        } catch SpendingError.unknownCheckpoint {}
        let local = try await other.spending(all)
        XCTAssertEqual(local.totals, [usd: 300])
        let wrongOperation = SpendingCheckpoint(storeToken: local.checkpoint.storeToken,
                                                revision: local.checkpoint.revision,
                                                operationID: report.checkpoint.operationID)
        do {
            _ = try await other.spending(all, through: wrongOperation)
            XCTFail("The operation ID must match the revision at the checkpoint")
        } catch SpendingError.unknownCheckpoint {}
        do {
            _ = try await other.source(for: XCTUnwrap(report.purchases.first))
            XCTFail("A different payment with the same amount cannot stand in for the original")
        } catch SpendingError.unavailableSource {}
    }

    func testBeforeCurrencyChoiceSeparatePendingFromMissingAndKeepCorrectedPriceEvidence() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        let tea = draft("Tea", "2.005")
        _ = try await store.submit(tea)
        _ = try await store.submit(draft("Milk", "4"))
        await store.close()
        let reopened = try LedgerStore(url: file)
        let query = SpendingQuery(items: .named(["tea", "bread"]))
        let pending = try await reopened.spending(query)
        XCTAssertEqual(pending.pending, [tea])
        XCTAssertEqual(pending.missing, ["bread"])
        XCTAssertTrue(pending.totals.isEmpty)
        XCTAssertFalse(pending.isComplete)
        _ = try await reopened.confirmCurrency(usd, prices: [tea.id: "2.05"])
        let answer = try await reopened.spending(query)
        XCTAssertEqual(answer.totals, [usd: 205])
        XCTAssertTrue(answer.pending.isEmpty)
        XCTAssertEqual(answer.missing, ["bread"])
        let purchase = try XCTUnwrap(answer.purchases.first)
        let source = try await reopened.source(for: purchase)
        XCTAssertEqual(source.first?.priorDraft, tea)
        XCTAssertEqual(source.first?.draft.amount, "2.05")
    }

    func testOnlyCurrencyConfirmationCanAttachAnEarlierPrice() async throws {
        let store = try LedgerStore(url: temporaryStore())
        let original = draft("Tea", "2")
        _ = try await store.submit(original)
        let snapshot = try await store.confirmCurrency(usd)
        let purchase = try XCTUnwrap(snapshot.purchases.first)
        let falseRepair = original.correctingPrice("3")
        do {
            _ = try await store.submit(falseRepair)
            XCTFail("A new payment must not borrow an old receipt")
        } catch LedgerError.conflict {}
        do {
            _ = try await store.edit(falseRepair, replacing: purchase)
            XCTFail("An edit must cite its predecessor through the revision chain")
        } catch LedgerError.conflict {}
        let report = try await store.spending(all)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.purchases, [purchase])
        let source = try await store.source(for: purchase)
        XCTAssertNil(try XCTUnwrap(source.first).priorDraft)
    }

    func testInterruptedDraftIsScopedAndBlocksCurrencyChangeUntilRecovery() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        _ = try await store.submit(draft("Milk", "2"))
        _ = try await store.confirmCurrency(usd)
        let before = try await store.spending(all)
        await store.close()

        // Simulate process death between committing the receipt and saving its payment.
        let bread = draft("Bread", "1.50")
        let db = try SQLiteDatabase.open(at: file, migrations: LedgerSchema.migrations)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = String(decoding: try encoder.encode(bread), as: UTF8.self)
        try db.insert("""
            INSERT INTO receipts(operation_id, kind, draft, received_ms, time_zone, locale)
            VALUES (?, 'add', ?, 1772582400000, 'UTC', 'en_US')
            """, [.text(bread.id.uuidString), .text(body)])
        db.close()

        let recovered = try LedgerStore(url: file)
        let live = try await recovered.spending(all)
        XCTAssertEqual(live.checkpoint, before.checkpoint)
        XCTAssertFalse(live.isHistorical)
        XCTAssertEqual(live.pending, [bread])
        XCTAssertFalse(live.isComplete)
        XCTAssertEqual(live.totals, [usd: 200])
        let previous = try await recovered.spending(all, through: before.checkpoint)
        XCTAssertTrue(previous.pending.isEmpty)
        XCTAssertEqual(previous.purchases, before.purchases)
        let milkOnly = try await recovered.spending(SpendingQuery(items: .named(["milk"])))
        XCTAssertTrue(milkOnly.isComplete)
        let otherDay = try await recovered.spending(SpendingQuery(items: .all, from: "2026-02-02"))
        XCTAssertTrue(otherDay.isComplete)
        XCTAssertTrue(otherDay.pending.isEmpty)
        do {
            _ = try await recovered.setDefaultCurrency(yen)
            XCTFail("Changing currency would reinterpret an outstanding receipt")
        } catch LedgerError.conflict {}
        _ = try await recovered.confirmCurrency(usd)
        _ = try await recovered.submit(bread)
        let complete = try await recovered.spending(all)
        XCTAssertTrue(complete.isComplete)
        XCTAssertEqual(complete.purchases.count, 2)
        XCTAssertEqual(complete.totals, [usd: 350])
    }

    func testDefaultChangePreservesEarlierCurrencyAcrossEditsAndRestart() async throws {
        let file = temporaryStore()
        let store = try LedgerStore(url: file)
        _ = try await store.submit(draft("Coffee", "1.25"))
        let snapshot = try await store.confirmCurrency(usd)
        let old = try XCTUnwrap(snapshot.purchases.first)
        _ = try await store.setDefaultCurrency(yen)
        _ = try await store.submit(draft("Coffee", "125"))
        _ = try await store.edit(draft("Coffee", "1.50"), replacing: old)
        await store.close()
        let reopened = try LedgerStore(url: file)
        let query = SpendingQuery(items: .named(["coffee"]))
        let report = try await reopened.spending(query)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.totals, [usd: 150, yen: 125])
        XCTAssertEqual(report.purchases.first { $0.id == old.id }?.currency, usd)
        let next = try await reopened.submit(draft("Coffee", "10"))
        XCTAssertEqual(next.currency, yen)
        let fresh = try await reopened.spending(query)
        XCTAssertEqual(fresh.totals, [usd: 150, yen: 135])
    }

    func testOverflowFailsTheWholeReportAndOtherSelectionsRemainUsable() async throws {
        let store = try LedgerStore(url: temporaryStore())
        _ = try await store.submit(draft("Large", "92233720368547758.07"))
        _ = try await store.confirmCurrency(usd)
        _ = try await store.submit(draft("Small", "0.01"))
        do {
            _ = try await store.spending(all)
            XCTFail("An overflowing sum cannot be reported as a partial total")
        } catch SpendingError.overflow {}
        let large = try await store.spending(SpendingQuery(items: .named(["large"])))
        XCTAssertEqual(large.totals, [usd: Int64.max])
        let small = try await store.spending(SpendingQuery(items: .named(["small"])))
        XCTAssertEqual(small.totals, [usd: 1])
    }
}
#endif
