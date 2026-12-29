import Foundation
import XCTest
@testable import Evermind

final class MoneyTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    func testPickerUsesPlatformCurrenciesAndTheirOwnPrecision() throws {
        let codes = LedgerCurrency.availableCodes
        XCTAssertEqual(codes, Set(codes).sorted())
        for (code, scale) in [("JPY", 0), ("USD", 2), ("KWD", 3)] {
            XCTAssertTrue(codes.contains(code))
            let currency = try XCTUnwrap(LedgerCurrency.lookup(code))
            XCTAssertEqual(currency.scale, scale)
            XCTAssertFalse(currency.name.isEmpty)
            XCTAssertEqual(currency, LedgerCurrency.lookup(code.lowercased()))
        }
        for invalid in ["", "US", "USDD", "$", "ZZZ", "USD ", "12$"] {
            XCTAssertNil(LedgerCurrency.lookup(invalid))
        }
        if let suggestion = LedgerCurrency.suggested {
            XCTAssertTrue(codes.contains(suggestion.code))
        }
    }

    func testBeforeAndAfterCurrencySelection() throws {
        let format = AmountFormat(locale: english)
        let yen = try XCTUnwrap(LedgerCurrency.lookup("JPY"))
        let dinar = try XCTUnwrap(LedgerCurrency.lookup("KWD"))
        try format.validate("0.001")
        XCTAssertEqual(try format.minorUnits("0.001", currency: dinar), 1)
        XCTAssertThrowsError(try format.minorUnits("0.001", currency: usd))
        XCTAssertEqual(try format.minorUnits("2", currency: yen), 2)
        XCTAssertEqual(try format.minorUnits("2", currency: usd), 200)
        XCTAssertEqual(try format.minorUnits("2", currency: dinar), 2_000)
        XCTAssertEqual(try format.minorUnits("2.5", currency: dinar), 2_500)
        XCTAssertThrowsError(try format.minorUnits("2.0", currency: yen))
        XCTAssertThrowsError(try format.minorUnits("2.000", currency: usd))
    }

    func testGroupedAndUngroupedAmountsAreExact() throws {
        let format = AmountFormat(locale: english)
        XCTAssertEqual(try format.minorUnits("1,500", currency: usd), 150_000)
        XCTAssertEqual(try format.minorUnits("1,500.25", currency: usd), 150_025)
        XCTAssertEqual(try format.minorUnits(" 1500.25 ", currency: usd), 150_025)
        XCTAssertEqual(try format.minorUnits("0.29", currency: usd), 29)
        XCTAssertEqual(try format.minorUnits("1,234,567.89", currency: usd), 123_456_789)
    }

    func testRejectsWholeTokenOnInvalidSyntax() {
        let format = AmountFormat(locale: english)
        let invalid = [
            "", " ", "0", "0.00", "000,000", "-2", "+2", ".5", "2.", "2.1.1",
            "2e5", "NaN", "²", "⅔", "2 kg", "USD 200", "1 500", "1\n500",
            "1,50", "1, 500", "1,,500", ",500", "1,500,", "1,50,000", "1000,000",
            "1.20,000", "1,500,Tea 150", "1,500, Tea 150"
        ]
        for token in invalid {
            XCTAssertThrowsError(try format.validate(token), token) { error in
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
        }
    }

    func testCapturedSeparatorsSurviveReplay() throws {
        let original = AmountFormat(locale: german)
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(AmountFormat.self, from: data)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(try restored.minorUnits("1.234,56", currency: usd), 123_456)
        XCTAssertEqual(try restored.minorUnits("1,50", currency: usd), 150)
        XCTAssertThrowsError(try restored.minorUnits("1,500", currency: usd))
        XCTAssertThrowsError(try restored.minorUnits("1,234.56", currency: usd))
        XCTAssertThrowsError(try AmountFormat(locale: english).minorUnits("1.234,56", currency: usd))
    }

    func testSecondaryGroupingAndLocaleDigits() throws {
        let indian = AmountFormat(locale: Locale(identifier: "en_IN"))
        XCTAssertEqual(try indian.minorUnits("1,50,000", currency: usd), 15_000_000)
        XCTAssertEqual(try indian.minorUnits("12,34,567.89", currency: usd), 123_456_789)
        XCTAssertThrowsError(try indian.minorUnits("123,456", currency: usd))
        let arabic = AmountFormat(locale: Locale(identifier: "ar_EG"))
        let amount = "١\(arabic.groupingSeparator)٢٣٤\(arabic.decimalSeparator)٥٦"
        XCTAssertEqual(try arabic.minorUnits(amount, currency: usd), 123_456)
        XCTAssertThrowsError(try arabic.validate("٠"))
    }

    func testOverflowIsRejectedIncludingCurrencyScaling() throws {
        let format = AmountFormat(locale: english)
        XCTAssertEqual(try format.minorUnits("92233720368547758.07", currency: usd), Int64.max)
        for invalid in ["92233720368547758.08", "92233720368547759", String(repeating: "9", count: 80)] {
            XCTAssertThrowsError(try format.minorUnits(invalid, currency: usd))
        }
    }

    func testFormattedAmountsKeepExactMinorUnitsWithoutCurrencySymbols() throws {
        XCTAssertEqual(usd.formatted(200, locale: english), "2.00")
        XCTAssertEqual(usd.formatted(150_025, locale: german), "1.500,25")
        XCTAssertEqual(usd.formatted(.max, locale: english), "92,233,720,368,547,758.07")
        for code in ["JPY", "USD", "KWD"] {
            let currency = try XCTUnwrap(LedgerCurrency.lookup(code))
            for locale in [english, german, Locale(identifier: "en_IN")] {
                let format = AmountFormat(locale: locale)
                for minor: Int64 in [1, 120, 123_456_789, Int64.max] {
                    let rendered = currency.formatted(minor, locale: locale)
                    XCTAssertEqual(try format.minorUnits(rendered, currency: currency), minor)
                }
            }
        }
    }
}
