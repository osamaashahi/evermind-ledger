import Foundation
import XCTest
@testable import Evermind

final class SpendingFilterTests: XCTestCase {
    func testLastDeselectionDoesNotBroadenTheSelection() throws {
        var filter = SpendingFilter()
        XCTAssertEqual(try filter.query(), SpendingQuery(items: .all))
        filter.toggle("Onions")
        filter.toggle("Carrots")
        XCTAssertEqual(try filter.query().namedItems, ["Onions", "Carrots"])
        filter.toggle("ONION")
        filter.toggle("carrot")
        XCTAssertThrowsError(try filter.query()) { XCTAssertEqual($0 as? SpendingError, .emptySelection) }
        filter.toggle("Unknown")
        XCTAssertEqual(try filter.query().namedItems, ["Unknown"])
        filter.selection = .all
        XCTAssertNil(try filter.query().namedItems)
    }

    func testInclusiveCalendarBoundsAndFixedDay() throws {
        var filter = SpendingFilter(today: "2024-02-29")
        filter.period = .day
        XCTAssertEqual(try filter.query(), SpendingQuery(items: .all, from: "2024-02-29", until: "2024-03-01"))
        filter.period = .range
        filter.first = "2024-03-10"
        XCTAssertThrowsError(try filter.query())
        filter.last = "2024-12-31"
        let range = try filter.query()
        XCTAssertTrue(range.includes(day: "2024-03-10"))
        XCTAssertTrue(range.includes(day: "2024-12-31"))
        XCTAssertFalse(range.includes(day: "2025-01-01"))
        filter.period = .day
        XCTAssertEqual(try filter.query().from, "2024-02-29")
    }

    @MainActor
    func testSessionRefreshesLiveSpendingAndRefusesReadsWhenLocked() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("ledger.sqlite")
        let ledger = LedgerSession { try LedgerStore(url: file) }
        let eur = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        let jpy = try XCTUnwrap(LedgerCurrency.lookup("JPY"))
        let day = "2026-04-01"
        let query = SpendingQuery(items: .named(["Tea"]), from: day)
        let tea = PurchaseDraft(id: UUID(), item: "Tea", amount: "4", format: AmountFormat(), paidDay: day)
        await ledger.load()
        try await ledger.apply(.add(tea))
        let pending = try await ledger.spending(query)
        XCTAssertEqual(pending.pending, [tea])
        let version = ledger.version
        try await ledger.apply(.confirm(eur))
        XCTAssertGreaterThan(ledger.version, version)
        let saved = try await ledger.spending(query)
        XCTAssertTrue(saved.isComplete)
        XCTAssertEqual(saved.totals, [eur: 400])
        let question = ChatInput(text: "/today", day: day, currency: eur)
        try await ledger.apply(.send(question))
        let original = try XCTUnwrap(saved.purchases.first)
        try await ledger.apply(.setDefault(jpy))
        let edit = PurchaseDraft(id: UUID(), item: "Tea", amount: "6", format: AmountFormat(), paidDay: day)
        try await ledger.apply(.edit(edit, original))
        let updated = try await ledger.spending(query)
        XCTAssertEqual(updated.totals, [eur: 600])
        let row = try XCTUnwrap(updated.purchases.first)
        let history = try await ledger.source(for: row)
        XCTAssertEqual(history.map(\.draft), [edit, tea])
        ledger.lock()
        do {
            _ = try await ledger.answer(for: question.id)
            XCTFail("A locked ledger returned a saved answer")
        } catch LedgerError.unavailable {}
        do {
            _ = try await ledger.spending(query)
            XCTFail("A locked ledger returned a spending report")
        } catch LedgerError.unavailable {}
        do {
            _ = try await ledger.source(for: row)
            XCTFail("A locked ledger returned a source")
        } catch LedgerError.unavailable {}
        await ledger.load()
        let prior = try await ledger.answer(for: question.id)
        XCTAssertEqual(prior?.totals, [eur: 400])
        let restored = try await ledger.spending(query)
        XCTAssertEqual(restored, updated)
        XCTAssertEqual(ledger.snapshot?.currency, jpy)
        ledger.lock()
    }
}
