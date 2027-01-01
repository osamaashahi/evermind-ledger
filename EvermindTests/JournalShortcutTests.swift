import Foundation
import XCTest
@testable import Evermind

final class JournalShortcutTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let day = "2026-11-01"

    func testOnlyNavigationLinksAreAccepted() throws {
        for intent in JournalShortcut.allCases {
            XCTAssertEqual(JournalShortcut(url: try XCTUnwrap(URL(string: "sumrise://" + intent.rawValue))), intent)
        }
        for value in ["sumrise://save", "sumrise://new?amount=100", "sumrise://today/delete",
                      "https://ask", "sumrise://evil@new", "sumrise://ask#question"] {
            XCTAssertNil(JournalShortcut(url: try XCTUnwrap(URL(string: value))), value)
        }
    }

    func testNameCompletionAndExactVersusPartialMatches() throws {
        let items = ["Orange juice", "Oranges", "orange", "Organic milk", "Milk", "Milk tea"]
        let payments = items.map {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: $0, amountMinor: 100, currency: usd, paidDay: day)
        }
        let snapshot = LedgerSnapshot(currency: usd, purchases: payments, pending: [])
        let options = JournalSuggestions(snapshot)
        XCTAssertEqual(options.matches(" oR"), ["Oranges", "Orange juice", "Organic milk"])
        XCTAssertEqual(options.matches("  milk   t"), ["Milk tea"])
        XCTAssertTrue(options.matches("Milk 50").isEmpty)
        XCTAssertTrue(options.matches("Milk ").isEmpty)
        let book = Daybook(snapshot)
        XCTAssertTrue(try XCTUnwrap(book.search("orange")).includesPartialMatches)
        XCTAssertFalse(try XCTUnwrap(book.search("oranges")).includesPartialMatches)
        XCTAssertEqual(book.search("oranges")?.totals?[usd], 200)
        XCTAssertEqual(ItemName.identity("Oranges"), ItemName.identity("Orange"))
        XCTAssertNotEqual(ItemName.identity("gas"), ItemName.identity("ga"))
        XCTAssertNotEqual(ItemName.identity("Oranges"), ItemName.identity("Orange juice"))
        let removed = LedgerSnapshot(currency: usd, purchases: [], pending: [], knownNames: options.labels)
        XCTAssertTrue(JournalSuggestions(removed).matches("or").isEmpty)
    }

    #if canImport(SQLite3)
    @MainActor
    func testFirstCurrencyOverrideAndInterruptedDetailsKeepOneReceipt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("journal.sqlite")
        let session = LedgerSession(regionalCurrency: { LedgerCurrency.lookup("EUR") }) { try LedgerStore(url: file) }
        await session.load()
        try await session.apply(.setDefault(usd))
        XCTAssertEqual(session.entryCurrency(), usd)
        let observer = try SQLiteDatabase.open(at: file)
        defer { observer.close() }
        try observer.script("""
            CREATE TRIGGER simulated_interruption BEFORE UPDATE OF state ON chat_messages
            BEGIN SELECT RAISE(ABORT,'interrupted after capture'); END;
            """)
        let input = ChatInput(text: "Dragon fruit", day: day, currency: usd)
        try await session.apply(.journalDetails(input))
        XCTAssertEqual(session.snapshot?.messages.first?.state, .received)
        XCTAssertEqual(session.snapshot?.messages.first?.id, input.id)
        try observer.script("DROP TRIGGER simulated_interruption")
        try await session.apply(.journalDetails(input))
        try await session.apply(.journalDetails(input))
        XCTAssertEqual(session.snapshot?.messages.map(\.id), [input.id])
        XCTAssertEqual(session.snapshot?.messages.first?.state, .review)
        XCTAssertEqual(session.snapshot?.purchases.count, 0)
        session.lock()
        await session.load()
        XCTAssertEqual(session.entryCurrency(), usd)
        XCTAssertEqual(session.snapshot?.messages.map(\.id), [input.id])
    }
    #endif
}
