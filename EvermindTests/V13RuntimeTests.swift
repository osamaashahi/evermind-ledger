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
    #else
    func testUnavailableRuntimeFailsClosed() async {
        do {
            _ = try await V13Runtime().predict("Just spent 4.75 on a latte.")
            XCTFail("Expected an unavailable runtime")
        } catch V13Runtime.Failure.unavailable {} catch { XCTFail("Unexpected error") }
    }
    #endif
}
