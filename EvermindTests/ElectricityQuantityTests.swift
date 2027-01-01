import Foundation
import XCTest
@testable import Evermind

final class ElectricityQuantityTests: XCTestCase {
    private let currency = LedgerCurrency(code: "PKR", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let day = "2026-06-18"

    private func input(_ text: String) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    private func entry(_ text: String) throws -> ChatEntry {
        let request = input(text)
        guard case .entries(let rows) = ConversationParser.journalRoute(request, known: []),
              let row = rows.first, rows.count == 1 else {
            throw LedgerError.conflict
        }
        let bytes = Array(request.text.utf8)
        XCTAssertEqual(Array(bytes[row.itemRange]), Array(row.item.utf8), text)
        if let amount = row.amount {
            let range = try XCTUnwrap(row.amountRange, text)
            XCTAssertEqual(Array(bytes[range]), Array(amount.utf8), text)
        } else {
            XCTAssertNil(row.amountRange, text)
        }
        return row
    }

    func testOnlyNewUnspecifiedElectricityUnitsDefaultToKilowattHours() {
        for item in ["Electricity", " Electricity   BILL ", "electric bill", "Power bill"] {
            for text in ["433", "433 units", "433unit", "433 KWH", "433 kWh", "433kilowatt-hours"] {
                XCTAssertEqual(LedgerQuantity.entered(text, decimalSeparator: ".", item: item)?.label, "433 kWh", text)
            }
            for text in ["433 pcs", "433 pieces", "433pc"] {
                XCTAssertEqual(LedgerQuantity.entered(text, decimalSeparator: ".", item: item)?.label, "433 pcs", text)
            }
        }
        for item in ["Oranges", "Power bank", "Electricity meters", "Utilities", ""] {
            XCTAssertEqual(LedgerQuantity.entered("6", decimalSeparator: ".", item: item)?.label, "6 pcs", item)
            XCTAssertEqual(LedgerQuantity.entered("6 units", decimalSeparator: ".", item: item)?.label, "6 pcs", item)
        }
        XCTAssertEqual(LedgerQuantity.entered("٤٣٣٫٥ kWh", decimalSeparator: "٫", item: "Electricity")?.label, "433.5 kWh")
        XCTAssertEqual(LedgerQuantity.entered("1,25 units", decimalSeparator: ",", item: "Electricity")?.label, "1.25 kWh")
        for text in ["0 kWh", "-1 kWh", "433 kW", "433 kWh each", "433kWh 2", "433"] {
            XCTAssertNil(LedgerQuantity.parse(text), text)
        }
    }

    func testOnlyStatedConsumptionIsRecordedAndPriceRemainsThePaidTotal() throws {
        let simple = try entry("Electricity 17320")
        XCTAssertEqual(simple.amount, "17320")
        XCTAssertNil(simple.quantity)
        for text in ["Electricity 433 units", "Electricity 433kWh", "433 units of electricity"] {
            let line = try entry(text)
            XCTAssertEqual(line.quantity, "433 kWh", text)
            XCTAssertNil(line.amount, text)
        }
        for text in [
            "Electricity 433 units 17320", "Electricity 433 kWh for 17320", "Electricity 433 for 17320",
            "433 units of electricity 17320", "433kWh electricity 17320", "Paid 17320 for 433 units of electricity",
            "Electricity bill 433 units for PKR 17320", "Bought 433 units of electricity for 17320"
        ] {
            let line = try entry(text)
            XCTAssertEqual(line.quantity, "433 kWh", text)
            XCTAssertEqual(line.amount, "17320", text)
        }
        XCTAssertEqual(try entry("Electricity 433 pcs for 17320").quantity, "433 pcs")
        XCTAssertEqual(try entry("6 units of oranges for 170").quantity, "6 pcs")
        for text in ["Electricity 433 17320", "Electricity 433 units for 40 each", "Electricity 433 kW for 17320"] {
            if case .entries = ConversationParser.journalRoute(input(text), known: []) { XCTFail(text) }
        }
        let offer = DaybookLanguage.offer(input("Is 433 units of electricity for 17320 cheaper?"))
        XCTAssertEqual(offer?.quantity, "433 kWh")
        XCTAssertEqual(offer?.amount, "17320")
    }

    func testUnitRatesCompareKilowattHoursOnly() throws {
        let kWh = try XCTUnwrap(LedgerQuantity.parse("433 kWh"))
        let price = try XCTUnwrap(kWh.unitPrice(amountMinor: 1_732_000, currency: currency))
        XCTAssertEqual(kWh.compatibleUnits, ["kWh"])
        XCTAssertEqual(price.per, "kWh")
        XCTAssertEqual(price.minorPerUnit, 4000)
        let same = try XCTUnwrap(LedgerQuantity.parse("1.5 kWh")?.unitPrice(amountMinor: 6000, currency: currency))
        XCTAssertEqual(price.difference(from: same), 0)
        let pieces = try XCTUnwrap(LedgerQuantity.parse("433 pcs")?.unitPrice(amountMinor: 1_732_000, currency: currency))
        XCTAssertNil(price.difference(from: pieces))
    }

    #if canImport(SQLite3)
    func testExistingPieceCountStaysIntactUntilExplicitQuantityCorrection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("electricity.sqlite")
        let store = try LedgerStore(url: url)
        // PKR precision differs between installed platform metadata versions.
        let localPKR = try XCTUnwrap(LedgerCurrency.lookup("PKR"))
        _ = try await store.chooseInitialCurrency(localPKR)
        func draft(_ quantity: String) -> PurchaseDraft {
            PurchaseDraft(id: UUID(), item: "Electricity", amount: "17320", format: format, paidDay: day, quantity: quantity)
        }
        let initial = try await store.submit(draft("433 pcs"))
        let old = try XCTUnwrap(initial.purchases.first)
        let message = ChatInput(text: "Electricity 433 units for 17320", day: day, format: format, currency: localPKR)
        let saved = try await store.saveJournalEntries(message, entries: [entry(message.text)])
        XCTAssertEqual(Set(LedgerPriceSeries.groups(in: saved).map(\.id.per)), ["pc", "kWh"])
        await store.close()

        let reopened = try LedgerStore(url: url)
        let read = try await reopened.snapshot()
        XCTAssertEqual(read.purchases.first(where: { $0.id == old.id }), old)
        let updated = try await reopened.edit(draft("433 kWh"), replacing: old)
        let corrected = try XCTUnwrap(updated.purchases.first(where: { $0.id == old.id }))
        XCTAssertEqual(corrected.amountMinor, old.amountMinor)
        XCTAssertEqual(corrected.unitPrice?.minorPerUnit, Decimal(try format.minorUnits("40", currency: localPKR)))
        XCTAssertEqual(updated.editHistory[old.id], [old])
        XCTAssertEqual(LedgerPriceSeries.groups(in: updated).count, 1)
        await reopened.close()
    }
    #endif
}
