#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class SpendingAnalysisTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let jpy = LedgerCurrency(code: "JPY", scale: 0)
    private let day = "2026-06-18"

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("analysis.sqlite")
    }

    private func draft(_ label: String, _ amount: String) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: label, amount: amount, format: format, paidDay: day)
    }

    func testCurrencySpecificExtremaTiesAveragesAndOriginalOrderAfterCorrection() async throws {
        let store = try LedgerStore(url: location())
        let tea = draft("Tea", "3")
        _ = try await store.submit(tea)
        let initial = try await store.confirmCurrency(usd)
        _ = try await store.submit(draft("Lunch", "12"))
        _ = try await store.submit(draft("Dinner", "12"))
        _ = try await store.setDefaultCurrency(jpy)
        _ = try await store.submit(draft("Coffee", "11"))
        _ = try await store.submit(draft("Milk", "10"))
        _ = try await store.edit(draft("Tea", "4"), replacing: XCTUnwrap(initial.purchases.first))

        let high = try await store.spending(.init(items: .all, metric: .largest))
        XCTAssertEqual(high.amounts, [usd: 1200, jpy: 11])
        XCTAssertEqual(Set(high.purchases.map(\.item)), ["Lunch", "Dinner", "Coffee"])
        let low = try await store.spending(.init(items: .all, metric: .smallest))
        XCTAssertEqual(low.amounts, [usd: 400, jpy: 10])
        let first = try await store.spending(.init(items: .all, metric: .first))
        XCTAssertEqual(first.purchases.map(\.id), [tea.id])
        let last = try await store.spending(.init(items: .all, metric: .latest))
        XCTAssertEqual(last.purchases.map(\.item), ["Milk"])
        let average = try await store.spending(.init(items: .all, metric: .average))
        XCTAssertEqual(average.amounts, [usd: 933, jpy: 10])
        XCTAssertEqual(average.purchases.count, 5)
        let count = try await store.spending(.init(items: .all, metric: .count))
        XCTAssertEqual(count.amounts, [:])
        XCTAssertEqual(count.purchases.count, 5)
    }

    func testCompareOnlySharedCurrenciesWithoutGaps() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.submit(draft("Tea", "2"))
        _ = try await store.confirmCurrency(usd)
        _ = try await store.submit(draft("Coffee", "4"))
        _ = try await store.setDefaultCurrency(jpy)
        _ = try await store.submit(draft("Coffee", "300"))
        let coffee = SpendingQuery(items: .named(["Coffee"]))
        let compare = SpendingQuery(items: .named(["Tea"]), metric: .compare, against: coffee.scope)
        let result = try await store.spending(compare)
        XCTAssertEqual(result.comparison?.totals, [jpy: 300, usd: 400])
        XCTAssertEqual(result.checkpoint, result.comparison?.checkpoint)
        XCTAssertEqual(result.differences, [usd: -200])
        _ = try await store.send(ChatInput(text: "Coffee ?", day: day, format: format, currency: jpy))
        let partial = try await store.spending(compare)
        XCTAssertEqual(partial.comparison?.priceCards, ["Coffee"])
        XCTAssertTrue(partial.differences.isEmpty)
    }

    func testNeverExecuteUnresolvedOrPartialComparisonAndReadOldQuestionJSON() throws {
        XCTAssertThrowsError(try SpendingQuery.clarification.validated())
        XCTAssertThrowsError(try SpendingQuery(items: .all, metric: .compare).validated())
        let missing = SpendingQuery(items: .named([]))
        XCTAssertThrowsError(try SpendingQuery(items: .all, metric: .compare, against: missing.scope).validated())
        let old = #"{"items":{"all":{}},"from":"2026-06-17","until":"2026-06-18"}"#
        let scope = try JSONDecoder().decode(SpendingQuery.self, from: Data(old.utf8))
        XCTAssertEqual(scope.metric, .total)
        XCTAssertEqual(scope, try scope.validated())
    }
}
#endif
