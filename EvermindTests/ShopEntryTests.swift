import Foundation
import XCTest
@testable import Evermind

final class ShopEntryTests: XCTestCase {
    let currency = LedgerCurrency(code: "USD", scale: 2)
    let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private func input(_ text: String) -> ChatInput {
        ChatInput(text: text, day: "2027-01-01", format: format, currency: currency)
    }

    func testShopSuffixAndVarietyKeepTheirOwnRowsAndOriginalAmounts() throws {
        let note = input("1 L milk (whole) 250 at Fresh Mart, 6 eggs (free-range) for 170 @ Café Rosa\nBread 150 from Shop A")
        XCTAssertEqual(JournalIntent.resolve(note, known: []), .expense)
        guard case .entries(let rows) = ConversationParser.journalRoute(note, known: []) else {
            return XCTFail("Expected three complete purchases")
        }
        XCTAssertEqual(rows.map(\.item), ["milk", "eggs", "Bread"])
        XCTAssertEqual(rows.map(\.shop), ["Fresh Mart", "Café Rosa", "Shop A"])
        XCTAssertEqual(rows.map(\.variety), ["whole", "free-range", nil])
        XCTAssertEqual(rows.map(\.quantity), ["1 L", "6 pcs", nil])
        XCTAssertEqual(rows.map(\.amount), ["250", "170", "150"])
        let bytes = Array(note.text.utf8)
        for row in rows {
            XCTAssertEqual(String(decoding: bytes[row.itemRange], as: UTF8.self), row.item)
            let price = try XCTUnwrap(row.amountRange)
            XCTAssertEqual(String(decoding: bytes[price], as: UTF8.self), row.amount)
        }
    }

    func testShopCannotSwallowAQuestionAnotherAmountOrAnIncompleteEntry() {
        for text in ["Milk 250 at", "Milk 250 at Fresh Mart 260", "Milk 250 at 5 per L",
                     "Milk 250 at Fresh Mart and eggs", "Milk 250 from salary", "Milk 250 at Shop B tomorrow",
                     "Milk 250 @ Shop A @ Shop B", "Milk (2 L) 250", "Milk (estimate) 250",
                     "Milk 250 at Fresh Mart unpaid", "Milk 250 at midnight", "Milk (pending) 250",
                     "Milk is 250 at the store", "Milk 250 at Shop B?", "How much was milk at Fresh Mart?"] {
            if case .entries = ConversationParser.journalRoute(input(text), known: ["milk"]) { XCTFail(text) }
        }
        for question in ["Milk 250 at Shop B?", "How much was milk at Fresh Mart?"] {
            XCTAssertEqual(JournalIntent.resolve(input(question), known: []), .question)
        }
    }

    func testTypedOfferIsReadOnlyAndSelectsTheVariety() throws {
        let note = input("Is 6 eggs (free-range) for 150 cheaper?")
        XCTAssertEqual(JournalIntent.resolve(note, known: []), .question)
        let offer = try XCTUnwrap(DaybookLanguage.offer(note))
        XCTAssertEqual(offer.item, "eggs")
        XCTAssertEqual(offer.variety, "free-range")
        XCTAssertEqual(offer.quantity, "6 pcs")
        XCTAssertNil(DaybookLanguage.offer(input("Is 6 eggs (150) for 120 cheaper?")))
    }

    #if canImport(SQLite3)
    func testShopComparisonFromComposerSurvivesRestore() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("shop.sqlite"))
        _ = try await store.submit(PurchaseDraft(id: UUID(), item: "Bread", amount: "20", format: format, paidDay: "2027-01-01"))
        let seed = try await store.confirmCurrency(currency)
        let request = input("1 L Milk (Whole) 250 at Shop A, 1 L Milk (Whole) 260 at Shop B, 1 L Milk (Skim) 190 at Shop C")
        guard case .entries(let entries) = ConversationParser.journalRoute(request, known: seed.knownNames) else {
            return XCTFail("Expected a measured shopping list")
        }
        _ = try await store.saveJournalEntries(request, entries: entries)
        let backup = try await store.archive()
        await store.close()
        let restored = try LedgerStore(url: folder.appendingPathComponent("restore.sqlite"))
        let snapshot = try await restored.restoreArchive(backup)
        let series = LedgerPriceSeries.groups(in: snapshot)
        XCTAssertEqual(series.count, 2)
        let whole = try XCTUnwrap(series.first { $0.id.variety == "whole" })
        XCTAssertEqual(whole.latestByShop.map(\.purchase.shop), ["Shop A", "Shop B"])
        XCTAssertEqual(whole.latestByShop.map(\.purchase.amountMinor), [25_000, 26_000])
        XCTAssertEqual(try snapshot.totals(on: "2027-01-01"), [currency: 72_000])
        let pending = input("Milk (Whole) ? @ Shop A")
        guard case .entries(let pendingEntries) = ConversationParser.journalRoute(pending, known: snapshot.knownNames) else {
            return XCTFail("A shop must not prevent saving an explicitly unpriced item")
        }
        _ = try await restored.saveJournalEntries(pending, entries: pendingEntries)
        let result = try await restored.spending(SpendingQuery(items: .named(["Milk"])))
        XCTAssertEqual(result.priceCardDetails[0], "Whole · Shop A")
        XCTAssertEqual(result.totals, [currency: 70_000])
        await restored.close()
    }
    #endif
}
