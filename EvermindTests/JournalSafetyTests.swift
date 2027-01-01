import Foundation
import XCTest
@testable import Evermind

final class JournalSafetyTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let us = AmountFormat(locale: Locale(identifier: "en_US"))

    func testLeadingZeroGroupsCannotBeSubmittedButEarlierAmountsStillVerify() throws {
        for (locale, value) in [("en_US", "0,500"), ("en_US", "00,500"), ("de_DE", "0.500"), ("ar_EG", "٠٬٥٠٠")] {
            let format = AmountFormat(locale: Locale(identifier: locale))
            let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: value, format: format, paidDay: "2026-06-02")
            XCTAssertThrowsError(try draft.validate())
            XCTAssertThrowsError(try draft.minorUnits(in: usd))
            XCTAssertEqual(try draft.historicalMinorUnits(in: usd), 50_000)
            XCTAssertTrue(format.hasAmbiguousGrouping(in: "Milk 3, Tea " + value))
            let input = ChatInput(text: "Tea " + value, format: format, currency: usd)
            if case .entries = ConversationParser.journalRoute(input, known: ["tea"]) { XCTFail("Unsafe save for " + value) }
        }
        for text in ["1,500", "10,500", "1,250.20", "0.50", "Coffee 10, Milk 20"] {
            XCTAssertFalse(us.hasAmbiguousGrouping(in: text))
        }
        for invalid in ["99999999999999999999", "0.0000000000000000001"] {
            XCTAssertThrowsError(try us.validate(invalid))
        }
    }

    func testChangingRegionWhileTypingPreservesNumberFormatUntilCleared() {
        let chat = UUID()
        let de = AmountFormat(locale: Locale(identifier: "de_DE"))
        var composers = ChatComposers()
        composers.update("Tea 1,", in: chat, format: de)
        composers.update("Tea 1,50", in: chat, format: us)
        let input = composers.input(in: chat, day: "2026-01-01", currency: usd)
        XCTAssertEqual(input.format, de)
        XCTAssertEqual(try input.format.minorUnits("1,50", currency: usd), 150)
        composers.update("", in: chat)
        composers.update("Coffee 5.20", in: chat, format: us)
        XCTAssertEqual(composers.input(in: chat, day: "2026-01-02", currency: usd).format, us)
    }

    func testEditableMoneyAndKeyboardEquivalentGrouping() throws {
        for name in ["en_US", "de_DE", "ar_EG", "en_IN", "de_CH", "fr_FR"] {
            let locale = Locale(identifier: name)
            let format = AmountFormat(locale: locale)
            let edit = usd.editable(123456789, locale: locale)
            XCTAssertFalse(edit.contains(format.groupingSeparator))
            XCTAssertEqual(try format.minorUnits(edit, currency: usd), 123456789)
        }
        let fr = AmountFormat(locale: Locale(identifier: "fr_FR"))
        XCTAssertEqual(try fr.minorUnits("1 230,45", currency: usd), 123045)
        XCTAssertTrue(fr.hasAmbiguousGrouping(in: "Milk 0 500"))
        XCTAssertFalse(fr.hasAmbiguousGrouping(in: "Milk 10 500"))
        XCTAssertThrowsError(try fr.validate("1 2"))
        XCTAssertThrowsError(try us.validate("1 230"))
        let swiss = AmountFormat(locale: Locale(identifier: "de_CH"))
        XCTAssertTrue(swiss.hasAmbiguousGrouping(in: "Milk 0'500"))
        XCTAssertEqual(try swiss.minorUnits("1'234.50", currency: usd), 123450)
    }

    func testPickerCivilDaysPreserveTodayAndExistingDatesAcrossTravel() throws {
        for name in ["Asia/Karachi", "America/New_York", "Pacific/Kiritimati"] {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            let noon = try XCTUnwrap(PurchaseDay.date("2026-06-02", zone: zone))
            let early = noon.addingTimeInterval(-36000)
            XCTAssertEqual(PurchaseDay.pickerLimit(original: "2026-06-01", now: early, zone: zone), noon)
            XCTAssertEqual(PurchaseDay.pickerLimit(original: nil, now: early, zone: zone), noon)
            XCTAssertEqual(PurchaseDay.pickerLimit(original: "2026-06-03", now: early, zone: zone),
                           PurchaseDay.date("2026-06-03", zone: zone))
        }
        XCTAssertNil(PurchaseDay.offset("9999-12-31", by: 1))
    }

    func testCompletionReplacesOnlyTrailingName() {
        let purchases = ["Milk", "Coffee", "Oranges"].map {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: $0, amountMinor: 300, currency: usd, paidDay: "2026-03-04")
        }
        let choices = JournalSuggestions(.init(currency: usd, purchases: purchases, pending: []))
        for (text, name, expected) in [
            ("2 L mil", "Milk", "2 L Milk "), ("Tea 1,200, cof", "Coffee", "Tea 1,200, Coffee "),
            ("Tea 80\n6 ora", "Oranges", "Tea 80\n6 Oranges "), ("mi", "Milk", "Milk "),
            ("Bread 10,  2L of mi", "Milk", "Bread 10,  2L of Milk ")
        ] {
            XCTAssertEqual(choices.composerMatches(text, format: us), [name])
            XCTAssertEqual(choices.completing(text, with: name, format: us), expected)
        }
        XCTAssertEqual(choices.completing("1,5 L mil", with: "Milk", format: AmountFormat(locale: Locale(identifier: "de_DE"))), "1,5 L Milk ")
        XCTAssertEqual(choices.completing("Coffee 8", with: "Milk", format: us), "Coffee 8")
    }

    #if canImport(SQLite3)
    func testDeltaOnlyForCompleteComparablePeriods() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LedgerStore(url: directory.appendingPathComponent("comparison.sqlite"))
        let day = "2026-04-01"
        let today = "2026-04-02"
        let before = SpendingQuery(items: .all, from: day, until: today)
        let after = SpendingQuery(items: .all, from: today, until: "2026-04-03")
        let compare = SpendingQuery(items: .all, from: after.from, until: after.until, metric: .compare, against: before.scope)
        _ = try await store.submit(PurchaseDraft(id: UUID(), item: "Tea", amount: "15", format: us, paidDay: day))
        _ = try await store.confirmCurrency(usd)
        let complete = try await store.spending(compare)
        XCTAssertEqual(complete.differences, [usd: -1500])
        _ = try await store.send(ChatInput(text: "Tea ?", day: today, format: us, currency: usd))
        let incomplete = try await store.spending(compare)
        XCTAssertTrue(incomplete.differences.isEmpty)
        await store.close()
    }
    #endif
}
