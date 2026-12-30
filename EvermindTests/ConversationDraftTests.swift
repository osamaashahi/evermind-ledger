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
}
#endif
