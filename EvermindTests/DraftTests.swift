import XCTest
@testable import Evermind

final class DraftTests: XCTestCase {
    func testLocalDayPreservesCalendarDateAcrossZones() throws {
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 12 * 3600))
        let west = try XCTUnwrap(TimeZone(secondsFromGMT: -11 * 3600))
        let timestamp = try XCTUnwrap(PurchaseDay.date("2024-02-29", zone: east))
        XCTAssertEqual(PurchaseDay.key(timestamp, zone: east), "2024-02-29")
        XCTAssertEqual(PurchaseDay.key(timestamp, zone: west), "2024-02-28")
        let local = try XCTUnwrap(PurchaseDay.date("2024-02-29", zone: west))
        XCTAssertEqual(PurchaseDay.key(local, zone: west), "2024-02-29")
    }

    func testRejectsInvalidDaysAndEmptyLabels() {
        for key in ["2026-02-29", "2024-00-01", "2023-12-32", "24-01-01", "2023-1-1"] {
            XCTAssertNil(PurchaseDay.date(key))
        }
        for item in [" ", "\n", "milk\0tea"] {
            let draft = PurchaseDraft(id: UUID(), item: item, amount: "2",
                                      format: AmountFormat(), paidDay: "2026-01-01")
            XCTAssertThrowsError(try draft.validate())
        }
    }

    func testReplayRetainsNumberFormatAndIdentity() throws {
        let draft = PurchaseDraft(id: UUID(), item: "Oats", amount: "1,50",
                                  format: AmountFormat(locale: Locale(identifier: "de_DE")),
                                  paidDay: "2026-01-01")
        let restored = try JSONDecoder().decode(PurchaseDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored, draft)
        XCTAssertEqual(try restored.minorUnits(in: LedgerCurrency(code: "EUR", scale: 2)), 150)
    }
}
