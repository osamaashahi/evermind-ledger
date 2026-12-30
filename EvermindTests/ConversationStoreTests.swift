#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ConversationStoreTests: XCTestCase {
    private let day = "2026-02-01"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let jpy = LedgerCurrency(code: "JPY", scale: 0)

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("chat.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    func testProbeQuoteQuestionAndAmbiguousQuantityCannotAutoPost() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Coffee 8"))
        let baseline = try await store.confirmCurrency(usd)

        let quote = try await store.send(input("They quoted 45 for a repair.", usd))
        XCTAssertEqual(quote.messages.last?.state, .review)
        XCTAssertNil(quote.messages.last?.attempt)

        let question = try await store.send(input("How much did I spend on coffee?", usd))
        XCTAssertEqual(question.messages.last?.state, .question)
        XCTAssertEqual(question.messages.last?.query?.namedItems, ["coffee"])
        XCTAssertNil(question.messages.last?.attempt)
        let query = try XCTUnwrap(question.messages.last?.query)
        let report = try await store.spending(query)
        XCTAssertEqual(report.totals, [usd: 800])
        XCTAssertEqual(report.purchases, baseline.purchases)
        XCTAssertEqual(report.unfinishedCount, 1) // the repair quote is still in review
        XCTAssertFalse(report.isComplete)
        let source = try await store.source(for: XCTUnwrap(report.purchases.first))
        XCTAssertEqual(source.first?.originalText, "Coffee 8")
        let original = try XCTUnwrap(question.messages.last?.input)
        XCTAssertThrowsError(try VerifiedPurchase.bind([("coffee", "45")], to: original))

        let cartons = input("I bought two cartons for 30.", usd)
        let processing = try await store.send(cartons, evaluateInterpreter: true)
        let attempt = try XCTUnwrap(processing.messages.last?.attempt)
        // Even a proposed purchase with verbatim spans cannot resolve the price basis.
        let proposal = ChatEntry(item: "two cartons", amount: "30", itemRange: 9..<20, amountRange: 25..<27)
        let checked = try await store.finishInterpretation(cartons.id, attempt: attempt, entries: [proposal])
        XCTAssertEqual(checked.messages.last?.state, .review)
        for snapshot in [quote, question, processing, checked] {
            XCTAssertEqual(snapshot.purchases, baseline.purchases)
            XCTAssertTrue(snapshot.pending.isEmpty)
            XCTAssertTrue(snapshot.waitingForPrice.isEmpty)
        }
    }

    func testNaturalQuestionAndVerifiedProposalUseTheSameFiveTurns() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let original = input("Paid 200 for milk and bought bread too.")
        let received = try await store.send(original, evaluateInterpreter: true)
        let token = try XCTUnwrap(received.messages.first?.attempt)
        XCTAssertTrue(received.purchases.isEmpty)
        // This supplies proposals, without claiming a live model produced them.
        let entries = try VerifiedPurchase.bind([("milk", "200"), ("bread", nil)], to: original)
        _ = try await store.finishInterpretation(original.id, attempt: token, entries: entries)
        let first = try await store.confirmCurrency(usd)
        let card = try XCTUnwrap(first.waitingForPrice.first)
        await store.close()
        let reopened = try LedgerStore(url: file)
        let second = try await reopened.send(input("Tea 150", usd))
        XCTAssertEqual(try second.totals(on: day), [usd: 35_000])
        XCTAssertEqual(second.pendingCount, 1)
        let reply = PriceReply(part: card, amount: "100", format: format)
        _ = try await reopened.answer(reply)
        _ = try await reopened.finishInterpretation(original.id, attempt: token, entries: entries)
        let named = try await reopened.send(input("How much did I spend on milk and bread?", usd))
        let pair = try await reopened.spending(XCTUnwrap(named.messages.last?.query))
        XCTAssertEqual(pair.totals, [usd: 30_000])
        let bread = try XCTUnwrap(pair.purchases.first { $0.item == "bread" })
        let source = try await reopened.source(for: bread)
        XCTAssertEqual(source.first?.originalText, original.text)
        XCTAssertEqual(source.first?.replyText, reply.amount)
        let all = try await reopened.send(input("How much did I spend today?", usd))
        let report = try await reopened.spending(XCTUnwrap(all.messages.last?.query))
        XCTAssertEqual(report.totals, [usd: 45_000])
        XCTAssertEqual(report.purchases.count, 3)
        XCTAssertTrue(report.isComplete)
    }

    func testInterruptedPurchaseAndLiveAnswersThroughRelaunch() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let first = input("Milk 200, Bread ?")
        let waiting = try await store.send(first)
        XCTAssertNil(waiting.currency)
        XCTAssertTrue(waiting.purchases.isEmpty)
        XCTAssertEqual(waiting.pending.map(\.item), ["Milk"])
        let bread = try XCTUnwrap(waiting.waitingForPrice.first)
        XCTAssertEqual(bread.item, "Bread")
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [20_000])
        await store.close()

        let reopened = try LedgerStore(url: file)
        let resumed = try await reopened.recoverConversation()
        XCTAssertEqual(resumed, saved)
        let tea = try await reopened.send(input("Tea 150", usd))
        XCTAssertEqual(try tea.totals(on: day), [usd: 35_000])
        XCTAssertEqual(tea.waitingForPrice, [bread])
        let milkOnly = try await reopened.spending(SpendingQuery(items: .named(["milk"])))
        XCTAssertTrue(milkOnly.isComplete)
        let partial = try await reopened.spending(SpendingQuery(items: .named(["milk", "bread", "coffee"])))
        XCTAssertEqual(partial.totals, [usd: 20_000])
        XCTAssertEqual(partial.priceCards, ["Bread"])
        XCTAssertEqual(partial.missing, ["coffee"])
        XCTAssertFalse(partial.isComplete)

        let reply = PriceReply(part: bread, amount: "100", format: format)
        let done = try await reopened.answer(reply)
        let repeated = try await reopened.answer(reply)
        XCTAssertEqual(repeated, done)
        XCTAssertEqual(done.pendingCount, 0)
        let named = try await reopened.send(input("/spent milk, bread", usd))
        let namedQuery = try XCTUnwrap(named.messages.last?.query)
        let pair = try await reopened.spending(namedQuery)
        XCTAssertEqual(pair.totals, [usd: 30_000])
        XCTAssertEqual(Set(pair.purchases.map(\.item)), ["Milk", "Bread"])
        XCTAssertTrue(pair.isComplete)
        for row in pair.purchases {
            let history = try await reopened.source(for: row)
            XCTAssertEqual(history.first?.originalText, first.text)
            XCTAssertEqual(history.first?.replyText, row.item == "Bread" ? "100" : nil)
        }
        let final = try await reopened.send(input("/today", usd))
        XCTAssertEqual(final.purchases, done.purchases)
        await reopened.close()

        let reader = try LedgerStore(url: file)
        let recovered = try await reader.recoverConversation()
        XCTAssertEqual(recovered.messages.compactMap(\.query).first, namedQuery)
        let today = try XCTUnwrap(recovered.messages.last?.query)
        XCTAssertEqual(today, SpendingQuery(items: .all, from: day, until: "2026-02-02"))
        let report = try await reader.spending(today)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.totals, [usd: 45_000])
        XCTAssertEqual(report.purchases.count, 3)
    }

    func testLatePriceUsesOriginalDayAndCurrencyAfterPreferenceChange() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Milk 200, Bread ?"))
        let saved = try await store.confirmCurrency(usd)
        let card = try XCTUnwrap(saved.waitingForPrice.first)
        let question = try await store.send(input("/today", usd))
        let dayQuery = try XCTUnwrap(question.messages.last?.query)
        _ = try await store.setDefaultCurrency(jpy)
        let tomorrow = "2026-02-02"
        _ = try await store.send(ChatInput(text: "Tea 150", day: tomorrow, format: format, currency: jpy))
        let number = ChatInput(text: "100.50", day: tomorrow, format: format, currency: jpy)
        let held = try await store.send(number)
        XCTAssertEqual(held.messages.last?.state, .number)
        XCTAssertEqual(held.waitingForPrice, [card])
        let next = try await store.answer(PriceReply(part: card, amount: number.text, format: format,
                                                     numberMessage: number.id))
        XCTAssertEqual(next.messages.last?.state, .linked)
        XCTAssertEqual(try next.totals(on: tomorrow), [jpy: 150])
        let prior = try await store.spending(dayQuery)
        XCTAssertEqual(prior.totals, [usd: 30_050])
        XCTAssertTrue(prior.isComplete)
    }

    func testBareNumberRequiresAnExplicitTargetAndCannotBeReusedOrReviveADiscard() async throws {
        let store = try LedgerStore(url: location())
        let first = try await store.send(input("Milk ?, Bread ?"))
        XCTAssertTrue(first.pending.isEmpty)
        let milk = try XCTUnwrap(first.waitingForPrice.first)
        let bread = try XCTUnwrap(first.waitingForPrice.last)
        let number = input("100")
        let held = try await store.send(number)
        XCTAssertTrue(held.purchases.isEmpty && held.pending.isEmpty)
        XCTAssertEqual(held.waitingForPrice, [milk, bread])
        let forMilk = PriceReply(part: milk, amount: number.text, format: format, numberMessage: number.id)
        let forBread = PriceReply(part: bread, amount: number.text, format: format, numberMessage: number.id)
        let priced = try await store.answer(forBread)
        XCTAssertEqual(priced.pending.map(\.item), ["Bread"])
        do {
            _ = try await store.answer(forMilk)
            XCTFail("One numeric message cannot close two cards")
        } catch LedgerError.conflict {}
        let confirmed = try await store.confirmCurrency(usd)
        XCTAssertEqual(confirmed.waitingForPrice, [milk])
        let delayed = PriceReply(part: milk, amount: "10", format: format)
        _ = try await store.discardCard(milk)
        let closed = try await store.discardCard(milk)
        do {
            _ = try await store.answer(delayed)
            XCTFail("A late reply must not reopen a discarded card")
        } catch LedgerError.conflict {}
        let latest = try await store.snapshot()
        XCTAssertEqual(latest, closed)
        XCTAssertEqual(latest.pendingCount, 0)
        XCTAssertEqual(latest.purchases.map(\.item), ["Bread"])
    }

    func testFirstCurrencyPriceRepairRetainsBothInputsAndRejectsChangedReplay() async throws {
        let store = try LedgerStore(url: location())
        let first = input("Bread ?")
        let waiting = try await store.send(first)
        let card = try XCTUnwrap(waiting.waitingForPrice.first)
        let reply = PriceReply(part: card, amount: "1.234", format: format)
        let pending = try await store.answer(reply)
        XCTAssertNil(pending.currency)
        XCTAssertEqual(pending.pending.first?.id, reply.id)
        let confirmed = try await store.confirmCurrency(usd, prices: [reply.id: "1.23"])
        let purchase = try XCTUnwrap(confirmed.purchases.first)
        XCTAssertEqual(purchase.amountMinor, 123)
        let history = try await store.source(for: purchase)
        XCTAssertEqual(history.first?.originalText, first.text)
        XCTAssertEqual(history.first?.replyText, reply.amount)
        XCTAssertEqual(history.first?.priorDraft?.amount, reply.amount)
        let again = try await store.answer(reply)
        XCTAssertEqual(again, confirmed)
        let different = AmountFormat(locale: Locale(identifier: "de_DE"))
        do {
            _ = try await store.answer(PriceReply(id: reply.id, part: card, amount: reply.amount, format: different))
            XCTFail("A replay cannot reinterpret the separators of the original reply")
        } catch LedgerError.conflict {}
    }

    func testEditingAndUndoingOnePartKeepsItsSiblingOpen() async throws {
        let store = try LedgerStore(url: location())
        let first = input("Milk 200, Bread ?")
        _ = try await store.send(first)
        let confirmed = try await store.confirmCurrency(usd)
        let milk = try XCTUnwrap(confirmed.purchases.first)
        let bread = try XCTUnwrap(confirmed.waitingForPrice.first)
        let edit = PurchaseDraft(id: UUID(), item: "Milk", amount: "230", format: format, paidDay: day)
        let edited = try await store.edit(edit, replacing: milk)
        let newMilk = try XCTUnwrap(edited.purchases.first)
        let history = try await store.source(for: newMilk)
        XCTAssertEqual(history.map(\.purchase.amountMinor), [23_000, 20_000])
        XCTAssertEqual(history.last?.originalText, first.text)
        let undone = try await store.undo(newMilk, operationID: UUID())
        XCTAssertEqual(undone.waitingForPrice, [bread])
        let result = try await store.answer(PriceReply(part: bread, amount: "100", format: format))
        XCTAssertEqual(result.purchases.map(\.item), ["Bread"])
        XCTAssertEqual(try result.totals(on: day), [usd: 10_000])
    }

    func testOnlyConfirmedMultiwordLabelsCanSkipReviewAfterReopen() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let first = input("Milk powder 500")
        let review = try await store.send(first)
        XCTAssertEqual(review.messages.first?.state, .review)
        XCTAssertTrue(review.pending.isEmpty && review.knownNames.isEmpty)
        let draft = PurchaseDraft(id: UUID(), item: "Milk powder", amount: "500", format: format, paidDay: day)
        _ = try await store.review(first.id, items: [.priced(draft)])
        _ = try await store.confirmCurrency(usd)
        await store.close()
        let reopened = try LedgerStore(url: file)
        let saved = try await reopened.send(input("Milk 220, MILK POWDER 400", usd))
        XCTAssertEqual(saved.pendingCount, 0)
        let powder = try await reopened.spending(SpendingQuery(items: .named(["Milk powder"])))
        XCTAssertEqual(powder.totals, [usd: 90_000])
        let milk = try await reopened.spending(SpendingQuery(items: .named(["Milk"])))
        XCTAssertEqual(milk.totals, [usd: 22_000])
    }

    func testExplicitCurrenciesNeedSeparateReviewBeforeFirstConfirmation() async throws {
        let store = try LedgerStore(url: location())
        let euro = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        let first = try await store.send(input("Milk 20 EUR"))
        XCTAssertEqual(first.messages.currencyHint(for: first.pending), euro)
        let conflicting = try await store.send(input("Tea 150 USD"))
        XCTAssertEqual(conflicting.messages.last?.state, .review)
        XCTAssertEqual(conflicting.pending.map(\.item), ["Milk"])
        do {
            _ = try await store.confirmCurrency(usd)
            XCTFail("An explicit code needs review before it can be overridden")
        } catch LedgerError.currency {}
        let saved = try await store.confirmCurrency(usd, overriding: euro)
        XCTAssertEqual(saved.purchases.map(\.item), ["Milk"])
        XCTAssertEqual(saved.currency, usd)
        XCTAssertEqual(saved.messages.last?.state, .review)
    }

    @MainActor
    func testFailedSendCanBeReplacedWithoutSavingItTwiceOnRelaunch() async throws {
        let file = location()
        let session = LedgerSession { try LedgerStore(url: file) }
        await session.load()
        try await session.apply(.send(input("Tea 150")))
        try await session.apply(.confirm(usd))
        let observer = try SQLiteDatabase.open(at: file)
        try observer.script("""
            CREATE TRIGGER fail_second BEFORE INSERT ON lines WHEN NEW.raw_label='Flour'
            BEGIN SELECT RAISE(ABORT,'synthetic second line failure'); END;
            """)
        let first = input("Onions 340, Flour 280", usd)
        try await session.apply(.send(first))
        XCTAssertEqual(session.snapshot?.messages.last?.state, .received)
        XCTAssertEqual(session.snapshot?.pendingCount, 1)
        try await session.apply(.send(input("Onions 340", usd)))
        try observer.script("DROP TRIGGER fail_second")
        observer.close()
        session.lock()
        await session.load()
        let restored = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(try restored.totals(on: day), [usd: 49_000])
        XCTAssertEqual(restored.pendingCount, 1)
        try await session.apply(.discardChat(first.id))
        XCTAssertEqual(session.snapshot?.pendingCount, 0)
        session.lock()
    }

    func testFailedSecondLineRollsBackEveryPartAndReceivedInputResumesExactlyOnce() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        _ = try await store.send(input("Tea 150"))
        _ = try await store.confirmCurrency(usd)
        let observer = try SQLiteDatabase.open(at: file)
        try observer.script("""
            CREATE TRIGGER fail_second BEFORE INSERT ON lines WHEN NEW.raw_label='Flour'
            BEGIN SELECT RAISE(ABORT,'synthetic second line failure'); END;
            """)
        let list = input("Onions 340, Flour 280, Bread ?", usd)
        do {
            _ = try await store.send(list)
            XCTFail("The synthetic failure must interrupt this list")
        } catch LedgerError.storage(_) {}
        let held = try await store.snapshot()
        XCTAssertEqual(held.messages.last?.state, .received)
        XCTAssertEqual(held.messages.last?.parts, [])
        XCTAssertEqual(held.purchases.map(\.item), ["Tea"])
        XCTAssertEqual(try observer.integer("SELECT count(*) FROM receipts"), 1)
        try observer.script("DROP TRIGGER fail_second")
        observer.close()
        await store.close()

        let reopened = try LedgerStore(url: file)
        let recovered = try await reopened.recoverConversation()
        XCTAssertEqual(recovered, held)
        let resumed = try await reopened.send(list)
        let replay = try await reopened.send(list)
        XCTAssertEqual(replay, resumed)
        XCTAssertEqual(replay.purchases.count, 3)
        XCTAssertEqual(replay.waitingForPrice.map(\.item), ["Bread"])
        XCTAssertEqual(replay.messages.count, 2)
        do {
            _ = try await reopened.send(ChatInput(id: list.id, text: "Milk 200", day: day,
                                                  format: format, currency: usd))
            XCTFail("An existing send ID must keep its original text")
        } catch LedgerError.conflict {}
    }
}
#endif
