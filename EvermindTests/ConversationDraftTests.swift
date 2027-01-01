#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ConversationDraftTests: XCTestCase {
    private let day = "2026-02-01"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("review.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    @MainActor
    func testSendingProseNeverStartsAutomaticRecordingOrChangesSpending() async throws {
        let file = location()
        let session = LedgerSession { try LedgerStore(url: file) }
        await session.load()
        let message = input("Paid 8 for coffee.")
        try await session.apply(.send(message))
        try await session.apply(.send(message))
        let review = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(review.messages.map(\.state), [.review])
        XCTAssertNil(review.messages.first?.attempt)
        XCTAssertTrue(review.pending.isEmpty)
        XCTAssertTrue(review.purchases.isEmpty)
        do {
            try await session.apply(.retryChat(message.id))
            XCTFail("An interpreter retry must not bypass review")
        } catch LedgerError.conflict {}
        try await session.apply(.discardChat(message.id))
        try await session.apply(.send(input("Tea 10")))
        try await session.apply(.confirm(usd))
        try await session.apply(.send(input("I paid 12 for dinner", usd)))
        try await session.apply(.send(input("How much did I spend today?", usd)))
        let snapshot = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(snapshot.messages.map(\.state), [.discarded, .posted, .review, .question])
        let query = try XCTUnwrap(snapshot.messages.last?.query)
        let answer = try await session.spending(query)
        XCTAssertEqual(answer.totals, [usd: 1000])
        XCTAssertEqual(answer.unfinishedCount, 1)
        session.lock()
    }

    @MainActor
    func testReviewSurvivesRestartAndOneSaveKeepsBothSources() async throws {
        let file = location()
        let session = LedgerSession { try LedgerStore(url: file) }
        await session.load()
        let original = input("Bought milk for 220 and bread for 150")
        try await session.apply(.send(original))
        let preview = try XCTUnwrap(session.snapshot?.messages.first?.proposal)
        XCTAssertEqual(try preview.total(locale: Locale(identifier: "en_US")), "370")
        XCTAssertEqual(preview.pricedCount, 2)
        XCTAssertEqual(session.snapshot?.pendingCount, 1)
        session.lock()
        await session.load()
        XCTAssertEqual(session.snapshot?.messages.first?.proposal, preview)
        try await session.apply(.confirmProposal(preview))
        let pending = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(pending.pending.map(\.amount), ["220", "150"])
        XCTAssertTrue(pending.purchases.isEmpty)
        XCTAssertEqual(pending.messages.first?.parts.compactMap(\.evidence), preview.entries)
        try await session.apply(.confirm(usd))
        let saved = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(try saved.totals(on: day), [usd: 37_000])
        XCTAssertEqual(saved.pendingCount, 0)
        for purchase in saved.purchases {
            let source = try await session.source(for: purchase)
            XCTAssertEqual(source.first?.originalText, original.text)
        }
        let bread = try XCTUnwrap(saved.purchases.first { $0.item == "bread" })
        try await session.replaceJournal(.erasePurchase(bread))
        session.lock()
        await session.load()
        XCTAssertEqual(try session.snapshot?.totals(on: day), [usd: 22_000])
        session.lock()
    }

    func testReplyCompletesLiveSpendingAndPreservesOriginalMissingPrice() async throws {
        let store = try LedgerStore(url: location())
        let sent = try await store.send(input("Paid 200 for milk and bought bread too."))
        let proposal = try XCTUnwrap(sent.messages.first?.proposal)
        XCTAssertEqual(proposal.pricedCount, 1)
        XCTAssertNil(proposal.price(for: proposal.entries[1]))
        _ = try await store.confirmProposal(proposal)
        let saved = try await store.confirmCurrency(usd)
        let bread = try XCTUnwrap(saved.waitingForPrice.first)
        XCTAssertEqual(bread.item, "bread")
        let question = input("How much did I spend on milk and bread?", usd)
        let asked = try await store.send(question)
        let query = try XCTUnwrap(asked.messages.last?.query)
        let before = try await store.answer(for: question.id)
        XCTAssertEqual(before?.totals, [usd: 20_000])
        XCTAssertEqual(before?.priceCards, ["bread"])
        _ = try await store.answer(PriceReply(part: bread, amount: "150", format: format))
        let after = try await store.spending(query)
        XCTAssertEqual(after.totals, [usd: 35_000])
        XCTAssertTrue(after.isComplete)
        let original = try await store.answer(for: question.id)
        XCTAssertEqual(original, before)
    }

    func testEditsReplaceTheSuggestionAndManualReviewDoesNotGuessThePayer() async throws {
        let store = try LedgerStore(url: location())
        for text in ["Sam paid 60 for dinner", "I bought two cartons for 30.", "They quoted 45 for a repair."] {
            let held = try await store.send(input(text))
            XCTAssertEqual(held.messages.last?.state, .review)
            XCTAssertNil(held.messages.last?.proposal)
        }
        let original = input("I paid 8 for iced tea")
        let sent = try await store.send(original)
        let proposal = try XCTUnwrap(sent.messages.last?.proposal)
        XCTAssertEqual(proposal.entries.map(\.item), ["iced tea"])
        let draft = PurchaseDraft(id: UUID(), item: "green tea", amount: "7", format: format, paidDay: day)
        _ = try await store.review(proposal.id, items: [.priced(draft)])
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.knownNames, ["green tea"])
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [700])
        let source = try await store.source(for: XCTUnwrap(saved.purchases.first))
        XCTAssertEqual(source.first?.originalText, original.text)
    }

    func testUnpricedItemAndFreshMultiwordNameCanBeConfirmed() async throws {
        let store = try LedgerStore(url: location())
        let sent = try await store.send(input("I bought a bus pass"))
        let missing = try XCTUnwrap(sent.messages.first?.proposal)
        XCTAssertNil(try missing.total())
        let waiting = try await store.confirmProposal(missing)
        XCTAssertEqual(waiting.waitingForPrice.map(\.item), ["bus pass"])
        XCTAssertTrue(waiting.knownNames.isEmpty)
        XCTAssertTrue(waiting.pending.isEmpty)
        let another = try await store.send(input("train ticket 20"))
        let confirmed = try await store.confirmProposal(XCTUnwrap(another.messages.last?.proposal))
        XCTAssertEqual(confirmed.pending.map(\.item), ["train ticket"])
        XCTAssertEqual(confirmed.knownNames, ["train ticket"])
    }

    func testDraftTotalsUseCapturedGroupingAndCheckedArithmetic() throws {
        let locale = Locale(identifier: "en_US")
        let german = AmountFormat(locale: Locale(identifier: "de_DE"))
        let prices = [("1.234,50", german), ("0.1", format), ("0.20", format)]
        XCTAssertEqual(try AmountFormat.total(prices, currency: nil, locale: locale), "1,234.80")
        XCTAssertEqual(try AmountFormat.total(prices, currency: usd, locale: locale), "USD 1,234.80")
        XCTAssertThrowsError(try AmountFormat.total([("0.001", format)], currency: usd))
        XCTAssertThrowsError(try AmountFormat.total([("92233720368547758.07", format), ("0.01", format)], currency: usd))
        XCTAssertEqual(try AmountFormat.total([("90071992547409.93", format)], currency: usd, locale: locale),
                       "USD 90,071,992,547,409.93")
    }
}
#endif
