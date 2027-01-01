#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ShopStorageTests: XCTestCase {
    private let day = "2027-01-01"
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("shops.sqlite")
    }

    func testLabelsFollowFirstPriceRepairEditsReportsAndErasure() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let draft = PurchaseDraft(id: UUID(), item: "Milk", amount: "25", format: format, paidDay: day,
                                  quantity: "1 L", shop: "Old Dairy", variety: "Whole")
        _ = try await store.submit(draft)
        let confirmed = try await store.confirmCurrency(usd, prices: [draft.id: "250"])
        let first = try XCTUnwrap(confirmed.purchases.first)
        XCTAssertEqual(first.shop, draft.shop)
        XCTAssertEqual(first.variety, draft.variety)
        let original = try await store.spending(SpendingQuery(items: .named(["Milk"])))
        let edit = PurchaseDraft(id: UUID(), item: draft.item, amount: "250", format: format, paidDay: day,
                                 quantity: draft.quantity, shop: "=Town, Market", variety: "A \"premium\"")
        let edited = try await store.edit(edit, replacing: first)
        let latest = try XCTUnwrap(edited.purchases.first)
        XCTAssertEqual(edited.editHistory[first.id], [first])
        XCTAssertEqual(latest.shop, edit.shop)
        XCTAssertEqual(latest.variety, edit.variety)
        XCTAssertEqual(try edited.totals(on: day), [usd: 25_000])
        let csv = String(decoding: edited.purchasesCSV(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Town, Market\",\"A \"\"premium\"\"\""))
        XCTAssertFalse(csv.contains("Old Dairy"))
        await store.close()
        let reopened = try LedgerStore(url: url)
        let history = try await reopened.spending(original.query, through: original.checkpoint)
        XCTAssertEqual(history.purchases, [first])
        let data = try await reopened.archive()
        await reopened.close()
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(data)
        XCTAssertEqual(restored, edited)
        let sources = try await copy.source(for: latest)
        XCTAssertEqual(sources.map(\.purchase), [latest, first])
        XCTAssertEqual(sources.last?.priorDraft, draft)
        _ = try await copy.erasePurchase(latest)
        let erased = String(decoding: try await copy.archive(), as: UTF8.self)
        for label in ["Old Dairy", "Whole", "Town, Market", "premium"] {
            XCTAssertFalse(erased.contains(label))
        }
    }

    func testPendingCorrectionCanClearLabelsWithoutResurrectingEvidence() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.chooseInitialCurrency(usd)
        let input = ChatInput(text: "Eggs", day: day, format: format, currency: usd)
        let original = try await store.addUnpriced(input, item: "Eggs", quantity: "6 pcs",
                                                   shop: "First", variety: "Brown")
        let part = try XCTUnwrap(original.waitingForPrice.first)
        XCTAssertEqual(part.shop, "First")
        XCTAssertEqual(part.variety, "Brown")
        let details = PendingItemDetails(item: part.item, quantity: part.quantity, paidDay: day, shop: "Second")
        let updated = try await store.editPending(part, details: details)
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(store.archive())
        XCTAssertEqual(restored, updated)
        let card = try XCTUnwrap(restored.waitingForPrice.first)
        XCTAssertEqual(card.shop, "Second")
        XCTAssertNil(card.variety)
        XCTAssertEqual(card.evidence?.variety, "Brown")
        let paid = try await copy.answer(PriceReply(part: card, amount: "10", format: format))
        let purchase = try XCTUnwrap(paid.purchases.first)
        XCTAssertEqual(purchase.shop, "Second")
        XCTAssertNil(purchase.variety)
        _ = try await store.eraseEntries([], pending: [card])
        let erased = String(decoding: try await store.archive(), as: UTF8.self)
        for label in ["First", "Second", "Brown"] { XCTAssertFalse(erased.contains(label)) }
    }

    func testV8PendingCorrectionSurvivesUpgradeAndLegacyRestore() async throws {
        let url = location()
        let db = try SQLiteDatabase.open(at: url, migrations: LedgerSchema.migrations.filter { $0.version <= 8 })
        let input = ChatInput(text: "Milk", day: day, format: format)
        let part = UUID()
        try db.execute("INSERT INTO chat_messages(id,input,received_ms,time_zone,state) VALUES(?,?,1,'GMT','posted')",
                       [.id(input.id), try LedgerStore.json(input)])
        try db.execute("INSERT INTO chat_parts(id,message_id,position,item) VALUES(?,?,0,'Milk')",
                       [.id(part), .id(input.id)])
        try db.execute("INSERT INTO pending_details VALUES(?,'Milk','1 L',?)", [.id(part), .text(day)])
        db.close()
        let upgraded = try LedgerStore(url: url)
        let snapshot = try await upgraded.snapshot()
        let card = try XCTUnwrap(snapshot.waitingForPrice.first)
        XCTAssertEqual(card.quantity, "1 L")
        XCTAssertNil(card.shop)
        XCTAssertNil(card.variety)
        let file = try JSONDecoder().decode(JournalArchive.self, from: await upgraded.archive())
        var rows = file.rows
        rows["pending_details"] = rows["pending_details"]?.map { Array($0.prefix(4)) }
        let legacy = try JSONEncoder().encode(JournalArchive(version: 8, rows: rows))
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(legacy)
        XCTAssertEqual(restored, snapshot)
    }

    func testInvalidLabelsCannotEnterLiveOrRestoredJournal() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: "Milk", day: day, format: format)
        var draft = PurchaseDraft(id: UUID(), item: "Milk", amount: "250", format: format, paidDay: day)
        XCTAssertNil(PurchaseDraft.trimmedLabel("  "))
        XCTAssertEqual(PurchaseDraft.trimmedLabel("  Town Market "), "Town Market")
        for label in [" Leading space", "", "A\nB", "A\u{0000}B", String(repeating: "a", count: 81)] {
            draft.shop = label
            XCTAssertThrowsError(try draft.validate())
            XCTAssertThrowsError(try PurchaseDraft.validateLabels(shop: nil, variety: label))
        }
        let held = try await store.addUnpriced(input, item: "Milk", quantity: nil)
        let part = try XCTUnwrap(held.waitingForPrice.first)
        _ = try await store.editPending(part, details: PendingItemDetails(item: "Milk", quantity: nil,
                                                                          paidDay: day, shop: "Shop"))
        let file = try JSONDecoder().decode(JournalArchive.self, from: await store.archive())
        var rows = file.rows
        rows["pending_details"]![0][4] = .text("Bad\nShop")
        let invalid = try JSONEncoder().encode(JournalArchive(version: file.version, rows: rows))
        do {
            _ = try await LedgerStore.verifyArchive(invalid)
            XCTFail("Invalid metadata was accepted")
        } catch is EntryError {}
    }
}
#endif
