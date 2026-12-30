#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class FrozenAnswerTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let yen = LedgerCurrency(code: "JPY", scale: 0)
    private let day = "2026-02-01"

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("answers.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil,
                       in chat: UUID = LedgerChat.originalID) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency, chatID: chat)
    }

    private func answer(_ question: ChatInput, in store: LedgerStore) async throws -> SpendingReport {
        let result = try await store.answer(for: question.id)
        let report = try XCTUnwrap(result)
        XCTAssertTrue(report.isHistorical)
        return report
    }

    func testIdenticalQuestionsKeepTheirOwnRevisionsThroughEditsReplayUndoAndRelaunch() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let entry = input("Yogurt 150")
        _ = try await store.send(entry)
        let saved = try await store.confirmCurrency(usd)
        let first = try XCTUnwrap(saved.purchases.first)
        let chat = try await store.newChat().activeChatID
        let before = input("How much did I spend on yogurt today?", usd, in: chat)
        _ = try await store.send(before)
        let correction = PurchaseDraft(id: UUID(), item: "Yogurt", amount: "180", format: format, paidDay: day)
        let changed = try await store.edit(correction, replacing: first)
        let second = try XCTUnwrap(changed.purchases.first)
        let after = input(before.text, usd, in: chat)
        _ = try await store.send(after)
        let replacement = PurchaseDraft(id: UUID(), item: "Lunch", amount: "182", format: format, paidDay: "2026-02-02")
        let moved = try await store.edit(replacement, replacing: second)
        _ = try await store.undo(XCTUnwrap(moved.purchases.first), operationID: UUID())
        let retried = try await store.send(before)
        XCTAssertEqual(retried.currentChatMessages.map(\.id), [before.id, after.id])
        await store.close()

        // First read after all the changes. A view cache cannot supply either result.
        let reopened = try LedgerStore(url: file)
        let old = try await answer(before, in: reopened)
        let corrected = try await answer(after, in: reopened)
        XCTAssertEqual(old.query, SpendingQuery(items: .named(["yogurt"]), from: day, until: "2026-02-02"))
        XCTAssertEqual(corrected.query, old.query)
        XCTAssertEqual(old.purchases, [first])
        XCTAssertEqual(old.totals, [usd: 15_000])
        XCTAssertEqual(corrected.purchases, [second])
        XCTAssertEqual(corrected.totals, [usd: 18_000])
        let evidence = try await reopened.source(for: XCTUnwrap(old.purchases.first))
        XCTAssertEqual(evidence.map(\.purchase), [first])
        XCTAssertEqual(evidence.first?.originalText, entry.text)
        let live = try await reopened.spending(old.query)
        XCTAssertTrue(live.purchases.isEmpty)
        XCTAssertEqual(live.missing, ["yogurt"])
    }

    func testYesterdayUsesTheCapturedDayAndKeepsItsOriginalTotalAfterAnEdit() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let yesterday = "2026-01-31"
        _ = try await store.send(ChatInput(text: "Tea 7", day: "2026-01-30", format: format))
        _ = try await store.confirmCurrency(usd)
        _ = try await store.send(ChatInput(text: "Yogurt 150", day: yesterday, format: format, currency: usd))
        let before = try await store.send(input("Milk 12", usd))
        let yogurt = try XCTUnwrap(before.purchases.first { $0.paidDay == yesterday })
        let question = input("how much did i pay yesterday", usd)
        let asked = try await store.send(question)
        XCTAssertEqual(asked.purchases, before.purchases)
        XCTAssertEqual(asked.currentChatMessages.last?.state, .question)
        let original = try await answer(question, in: store)
        XCTAssertEqual(original.query, SpendingQuery(items: .all, from: yesterday, until: day))
        XCTAssertEqual(original.purchases, [yogurt])
        XCTAssertEqual(original.totals, [usd: 15_000])

        let edit = PurchaseDraft(id: UUID(), item: yogurt.item, amount: "180", format: format, paidDay: yesterday)
        let changed = try await store.edit(edit, replacing: yogurt)
        await store.close()
        let reopened = try LedgerStore(url: file)
        let again = input(question.text, usd)
        let latest = try await reopened.send(again)
        XCTAssertEqual(latest.purchases, changed.purchases)
        let updated = try await answer(again, in: reopened)
        XCTAssertEqual(updated.totals, [usd: 18_000])
        let earlier = try await answer(question, in: reopened)
        XCTAssertEqual(earlier, original)
    }

    func testSeparateZeroRevisionAnswersRememberTheirOwnGapsBeforeFirstCurrency() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let empty = input("/today")
        _ = try await store.send(empty)
        let pending = try await store.send(input("Milk 5, Bread ?"))
        let card = try XCTUnwrap(pending.waitingForPrice.first)
        let review = input("I paid 8 for coffee")
        _ = try await store.send(review)
        let question = input("/spent milk, bread, tea")
        _ = try await store.send(question)
        _ = try await store.discardMessage(review.id)
        _ = try await store.confirmCurrency(usd)
        _ = try await store.answer(PriceReply(part: card, amount: "3", format: format))
        _ = try await store.send(input("Tea 2", usd))
        await store.close()

        let reopened = try LedgerStore(url: file)
        let blank = try await answer(empty, in: reopened)
        let partial = try await answer(question, in: reopened)
        XCTAssertEqual(blank.checkpoint.revision, 0)
        XCTAssertEqual(partial.checkpoint, blank.checkpoint)
        XCTAssertTrue(blank.isComplete && blank.purchases.isEmpty && blank.totals.isEmpty)
        XCTAssertTrue(partial.purchases.isEmpty && partial.totals.isEmpty)
        XCTAssertEqual(partial.pending, pending.pending)
        XCTAssertEqual(partial.priceCards, ["Bread"])
        XCTAssertEqual(partial.missing, ["tea"])
        XCTAssertEqual(partial.unfinishedCount, 1)
        let live = try await reopened.spending(partial.query)
        XCTAssertTrue(live.isComplete)
        XCTAssertEqual(live.totals, [usd: 1000])
    }

    func testNewPaymentsDoNotChangeEarlierCurrencySubtotalsOrSources() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Tea 2.75"))
        _ = try await store.confirmCurrency(usd)
        _ = try await store.setDefaultCurrency(yen)
        let saved = try await store.send(input("Train 800", yen))
        let request = input("/today", yen)
        _ = try await store.send(request)
        _ = try await store.send(input("Soda 100", yen))
        _ = try await store.setDefaultCurrency(usd)
        _ = try await store.send(input("Tea 3", usd))
        let original = try await answer(request, in: store)
        XCTAssertEqual(original.totals, [usd: 275, yen: 800])
        XCTAssertEqual(original.purchases, saved.purchases)
        let live = try await store.spending(original.query)
        XCTAssertEqual(live.totals, [usd: 575, yen: 900])
    }

    func testOverflowCannotTurnIntoAPartialOrLaterAnswer() async throws {
        let store = try LedgerStore(url: location())
        let large = PurchaseDraft(id: UUID(), item: "Large", amount: "92233720368547758.07",
                                  format: format, paidDay: day)
        _ = try await store.submit(large)
        _ = try await store.confirmCurrency(usd)
        let more = try await store.send(input("Tea 0.01", usd))
        let request = input("/today", usd)
        _ = try await store.send(request)
        let tea = try XCTUnwrap(more.purchases.first { $0.item == "Tea" })
        _ = try await store.undo(tea, operationID: UUID())
        do {
            _ = try await store.answer(for: request.id)
            XCTFail("An overflowing result became a different total")
        } catch SpendingError.overflow {}
        let next = input("/today", usd)
        _ = try await store.send(next)
        let current = try await answer(next, in: store)
        XCTAssertEqual(current.totals, [usd: Int64.max])
    }

    func testQuestionAndAnswerCommitTogetherAndCannotBeReplaced() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let db = try SQLiteDatabase.open(at: file)
        defer { db.close() }
        try db.script("""
            CREATE TRIGGER interrupt_answer AFTER UPDATE OF answer ON chat_messages
            WHEN NEW.state='question' BEGIN SELECT RAISE(ABORT,'synthetic failure'); END;
            """)
        let question = input("/today")
        do {
            _ = try await store.send(question)
            XCTFail("Expected an interrupted answer")
        } catch LedgerError.storage(_) {}
        XCTAssertEqual(try db.strings("SELECT state FROM chat_messages"), ["received"])
        XCTAssertEqual(try db.integer("SELECT count(*) FROM chat_messages WHERE query IS NULL AND answer IS NULL"), 1)
        try db.script("DROP TRIGGER interrupt_answer")
        XCTAssertThrowsError(try db.script("UPDATE chat_messages SET state='question', query='{}'"))
        _ = try await store.send(question)
        XCTAssertThrowsError(try db.script("UPDATE chat_messages SET answer=NULL"))
        XCTAssertThrowsError(try db.script("UPDATE chat_messages SET answer='{}'"))
        let saved = try await answer(question, in: store)
        XCTAssertTrue(saved.isComplete && saved.purchases.isEmpty)
    }

    func testV5UpgradeAndRollbackNeverInventAnAnswerForAnOldQuestion() async throws {
        let file = location()
        let old = LedgerSchema.migrations.filter { $0.version <= 5 }
        let db = try SQLiteDatabase.open(at: file, migrations: old)
        let legacy = input("/today")
        let scope = SpendingQuery(items: .all, from: day, until: "2026-02-02")
        let encoded = String(decoding: try JSONEncoder().encode(legacy), as: UTF8.self)
        let query = String(decoding: try JSONEncoder().encode(scope), as: UTF8.self)
        try db.insert("""
            INSERT INTO chat_messages(id,input,received_ms,time_zone,state,query)
            VALUES(?,?,1,'UTC','question',?)
            """, [.id(legacy.id), .text(encoded), .text(query)])
        let schema = try db.strings("SELECT name FROM sqlite_schema ORDER BY name")
        db.close()
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, beforeCommit: { throw LedgerError.unavailable }))
        let restored = try SQLiteDatabase.open(at: file, migrations: old)
        XCTAssertEqual(try restored.integer("PRAGMA user_version"), 5)
        XCTAssertEqual(try restored.strings("SELECT name FROM sqlite_schema ORDER BY name"), schema)
        XCTAssertEqual(try restored.strings("SELECT input FROM chat_messages"), [encoded])
        restored.close()

        let store = try LedgerStore(url: file)
        _ = try await store.send(input("Tea 2"))
        _ = try await store.confirmCurrency(usd)
        let retry = try await store.send(legacy)
        XCTAssertEqual(retry.messages.first?.query, scope)
        let missing = try await store.answer(for: legacy.id)
        XCTAssertNil(missing)
        let next = input(legacy.text, usd)
        _ = try await store.send(next)
        let saved = try await answer(next, in: store)
        XCTAssertEqual(saved.totals, [usd: 200])
    }
}
#endif
