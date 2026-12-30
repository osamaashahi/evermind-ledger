import Foundation
import XCTest
@testable import Evermind

final class V13RuntimeTests: XCTestCase {
    func testBundledModelHasExactPayloadAndRejectsCorruption() throws {
        let url = try V13Runtime.asset("weights")
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        let script = try String(contentsOf: V13Runtime.asset("js"), encoding: .utf8)
        XCTAssertTrue(script.contains("function predictV13("))
        try V13Runtime.withWeights(bytes) { pointer in
            XCTAssertEqual(strlen(pointer), 64_672_967)
        }
        XCTAssertThrowsError(try V13Runtime.withWeights(bytes.prefix(100)) { _ in XCTFail("Short model accepted") })
        var corrupt = bytes
        corrupt[corrupt.count / 2] ^= 1
        XCTAssertThrowsError(try V13Runtime.withWeights(corrupt) { _ in XCTFail("Damaged model accepted") })
    }

    #if canImport(JavaScriptCore)
    @MainActor
    func testBundledModelThroughConfirmationAndCurrency() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = V13Runtime()
        let session = LedgerSession(suggestionModel: model, timeout: .seconds(30)) {
            try LedgerStore(url: url.appendingPathComponent("runtime.sqlite"))
        }
        await session.load()
        let input = ChatInput(text: "Just spent 4.75 on a latte.", format: AmountFormat(locale: Locale(identifier: "en_US")))
        let start = ContinuousClock.now
        try await session.apply(.send(input))
        XCTAssertNotNil(session.snapshot?.messages.first?.suggestionAttempt)
        while session.snapshot?.messages.first?.suggestionAttempt != nil {
            guard start.duration(to: .now) < .seconds(35) else { return XCTFail("Model job timed out") }
            try await Task.sleep(for: .milliseconds(20))
        }
        print("V13 cold draft in \(start.duration(to: .now))")
        let snapshot = try XCTUnwrap(session.snapshot)
        let message = try XCTUnwrap(snapshot.messages.first)
        let draft = try XCTUnwrap(message.proposal)
        XCTAssertTrue(draft.modelSuggested)
        XCTAssertEqual(try XCTUnwrap(message.prediction).readyScore, 0.9664286129248, accuracy: 0.000002)
        XCTAssertEqual(draft.entries.map(\.item), ["latte"])
        XCTAssertEqual(draft.entries.compactMap(\.amount), ["4.75"])
        XCTAssertTrue(snapshot.purchases.isEmpty && snapshot.pending.isEmpty && message.parts.isEmpty)
        try await session.apply(.confirmProposal(draft))
        XCTAssertEqual(session.snapshot?.pending.count, 1)
        XCTAssertTrue(session.snapshot?.purchases.isEmpty == true)
        try await session.apply(.confirm(LedgerCurrency(code: "USD", scale: 2)))
        XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor), [475])
        session.lock()

        // Reuse the actual same JS context. Neither the quote nor the prior
        // confirmed purchase supplies any evidence to the next question.
        let quote = try await model.predict("They quoted 45 for a repair.")
        let question = try await model.predict("How much did I spend on coffee?")
        XCTAssertEqual(quote.intent, "quote")
        XCTAssertEqual(question.intent, "question")
        XCTAssertFalse(question.ready)
        XCTAssertNil(question.paid)
        let replay = try await model.predict(input.text)
        XCTAssertEqual(replay, message.prediction)
        await model.unload()
    }

    func testYogurtEditPreservesTheOriginalAnswerInAnotherChat() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = url.appendingPathComponent("chats.sqlite")
        let store = try LedgerStore(url: file)
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        let usd = LedgerCurrency(code: "USD", scale: 2)
        let input = ChatInput(text: "Yogurt for 150", day: "2026-02-01", format: format)
        let pending = try await store.send(input, suggest: true)
        let attempt = try XCTUnwrap(pending.currentChatMessages.first?.suggestionAttempt)
        let model = V13Runtime()
        let predicted = try await model.predict(input.text)
        let result = try await store.finishSuggestion(input.id, attempt: attempt, prediction: predicted)
        let proposal = try XCTUnwrap(result.currentChatMessages.first?.proposal)
        XCTAssertTrue(proposal.modelSuggested)
        XCTAssertTrue(result.purchases.isEmpty && result.pending.isEmpty)
        _ = try await store.confirmProposal(proposal)
        let paid = try await store.confirmCurrency(usd)
        let original = try XCTUnwrap(paid.purchases.first)
        XCTAssertEqual(original.amountMinor, 15_000)
        XCTAssertEqual(original.item, "Yogurt")
        let second = try await store.newChat()
        let question = ChatInput(text: "How much did I spend today?", day: input.day,
                                 format: format, currency: usd, chatID: second.activeChatID)
        let asked = try await store.send(question)
        let query = try XCTUnwrap(asked.currentChatMessages.first?.query)
        let firstReport = try await store.answer(for: question.id)
        XCTAssertEqual(firstReport?.totals, [usd: 15_000])
        XCTAssertEqual(firstReport?.purchases, [original])
        let updated = PurchaseDraft(id: UUID(), item: original.item, amount: "180", format: format, paidDay: input.day)
        _ = try await store.edit(updated, replacing: original)
        await store.close()
        let reopened = try LedgerStore(url: file)
        let previous = try await reopened.answer(for: question.id)
        XCTAssertEqual(previous, firstReport)
        let next = ChatInput(text: question.text, day: question.day, format: format,
                             currency: usd, chatID: question.chatID)
        _ = try await reopened.send(next)
        let latest = try await reopened.answer(for: next.id)
        XCTAssertEqual(latest?.totals, [usd: 18_000])
        let report = try await reopened.spending(query)
        XCTAssertEqual(report.totals, [usd: 18_000])
        XCTAssertEqual(report.purchases.count, 1)
        let snapshot = try await reopened.selectChat(input.chatID)
        let yogurt = try XCTUnwrap(snapshot.purchases.first)
        XCTAssertEqual(snapshot.currentChatMessages.map(\.input.text), [input.text])
        XCTAssertEqual(snapshot.currentChatTitle, "Yogurt")
        XCTAssertEqual(ExpenseEdits(yogurt, history: snapshot.editHistory[original.id] ?? []).previousPrice, original)
        XCTAssertEqual(yogurt.amountMinor, 18_000)
        let source = try await reopened.source(for: yogurt)
        XCTAssertEqual(source.map(\.purchase.amountMinor), [18_000, 15_000])
        await reopened.close()
    }
    #else
    func testUnavailableRuntimeFailsClosed() async {
        do {
            _ = try await V13Runtime().predict("Just spent 4.75 on a latte.")
            XCTFail("Expected an unavailable runtime")
        } catch V13Runtime.Failure.unavailable {} catch { XCTFail("Unexpected error") }
    }
    #endif
}
