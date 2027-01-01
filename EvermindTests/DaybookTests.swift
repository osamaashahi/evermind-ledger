import Foundation
import XCTest
@testable import Evermind

final class DaybookTests: XCTestCase {
    private let day = "2026-12-30"
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    func testCalendarAnchorsCivilDaysAndKeepsOlderSelectionVisible() {
        let dates = Daybook.strip(selected: "2024-02-29", today: "2024-03-01")
        XCTAssertEqual(dates.count, 7)
        XCTAssertEqual(dates.suffix(2), ["2024-02-29", "2024-03-01"])
        XCTAssertEqual(Daybook.strip(selected: "2023-12-31", today: day).last, "2023-12-31")
    }

    func testPositionFollowsSurvivingRowsAfterDeletion() {
        func entry(_ name: String) -> Daybook.Entry {
            .purchase(Purchase(id: UUID(), lineID: UUID(), revision: 1, item: name,
                               amountMinor: 100, currency: usd, paidDay: day))
        }
        let tea = entry("Tea"), bread = entry("Bread"), milk = entry("Milk")
        var group = Daybook.Day(id: day, entries: [tea, bread, milk])
        let position = Daybook.Position(bread.id, in: group)
        group.entries = [bread, milk]
        XCTAssertEqual(position.target(in: [group]), bread.id)
        group.entries = [tea, milk]
        XCTAssertEqual(position.target(in: [group]), milk.id)
        group.entries = [tea]
        XCTAssertEqual(position.target(in: [group]), tea.id)
        group.entries = []
        XCTAssertNil(position.target(in: [group]))
        let previous = Daybook.Day(id: "2026-12-29", entries: [tea])
        XCTAssertEqual(position.target(in: [previous]), previous.id)
        XCTAssertNil(position.target(in: []))
    }

    func testMultiCurrencyTotalsStaySeparateAndNeverWrap() throws {
        func row(_ amount: Int64, _ code: LedgerCurrency) -> Purchase {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Coffee",
                     amountMinor: amount, currency: code, paidDay: day)
        }
        let jpy = LedgerCurrency(code: "JPY", scale: 0)
        let rows = [row(.max, usd), row(500, jpy)]
        let book = Daybook(LedgerSnapshot(currency: usd, purchases: rows, pending: []))
        XCTAssertEqual(book.day(day).totals, [usd: .max, jpy: 500])
        let overflow = Daybook(LedgerSnapshot(currency: usd, purchases: rows + [row(1, usd)], pending: []))
        XCTAssertNil(overflow.day(day).totals)
        XCTAssertNil(try XCTUnwrap(overflow.search("COFFEE")).totals)
        XCTAssertTrue(book.day("2026-12-29").entries.isEmpty)
    }

    func testSearchShowsMatchedDatesAndPendingButTotalsOnlyPaidMatches() throws {
        let previous = "2026-12-29"
        let jpy = LedgerCurrency(code: "JPY", scale: 0)
        func row(_ item: String, _ amount: Int64, _ code: LedgerCurrency, _ date: String) -> Purchase {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: item,
                     amountMinor: amount, currency: code, paidDay: date)
        }
        let rows = [
            row("Oat milk", 450, usd, day), row("Egg", 225, usd, day),
            row("Milk", 350, usd, previous), row("Milk", 250, jpy, previous),
            row("Bread", 500, usd, "2026-12-27")
        ]
        let draft = PurchaseDraft(id: UUID(), item: "Soy milk", amount: "999", format: format, paidDay: day)
        let index = Daybook(LedgerSnapshot(currency: usd, purchases: rows, pending: [draft]))
        let result = try XCTUnwrap(index.search("  MILK  "))
        XCTAssertEqual(result.days.map(\.id), [day, previous])
        XCTAssertEqual(result.pending, 1)
        XCTAssertEqual(result.days.first?.totals, [usd: 450])
        XCTAssertEqual(result.totals, [usd: 800, jpy: 250])
        XCTAssertEqual(index.search("soy")?.totals, [:])
        XCTAssertEqual(index.search("eggs")?.totals, [usd: 225])
        XCTAssertEqual(index.search("oat  mi")?.totals, [usd: 450])
        XCTAssertEqual(index.search("tea")?.days.count, 0)
        XCTAssertNil(index.search("   "))
    }

    func testRestoredExpenseOnlyShowsEditedWhenItsContentsChanged() {
        let id = UUID()
        func row(_ revision: Int64, quantity: String? = nil) -> Purchase {
            Purchase(id: id, lineID: UUID(), revision: revision, item: "Milk",
                     amountMinor: 405, currency: usd, paidDay: day, quantity: quantity)
        }
        let restored = row(3)
        var snapshot = LedgerSnapshot(currency: usd, purchases: [restored], pending: [], editHistory: [id: [row(1)]])
        XCTAssertFalse(Daybook.Entry.purchase(restored).wasEdited(in: snapshot))
        snapshot.editHistory[id] = [row(1, quantity: "1 L"), row(2)]
        XCTAssertTrue(Daybook.Entry.purchase(restored).wasEdited(in: snapshot))
    }

    func testTrendUsesOnlySameItemCurrencyAndMeasurement() {
        func line(_ quantity: String?, _ code: LedgerCurrency) -> Purchase {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Rice",
                     amountMinor: 400, currency: code, paidDay: day, quantity: quantity)
        }
        let first = line("5 kg", usd)
        let prior = line("500 g", usd)
        let matches = [line(nil, usd), first, line("1 pack", usd),
                       line("1 kg", LedgerCurrency(code: "JPY", scale: 0)), prior, line("10 kg", usd)]
        let query = SpendingQuery(items: .named(["Rice"]), metric: .unitPrice)
        XCTAssertEqual(query.contributions(matches), [first, prior])
        XCTAssertThrowsError(try SpendingQuery(items: .all, metric: .unitPrice).validated())
        XCTAssertNil(DaybookLanguage.priceQuestion(ChatInput(text: "Is rice and milk getting cheaper?")))
        XCTAssertNil(DaybookLanguage.priceQuestion(ChatInput(text: "Is rice getting cheaper this month?")))
    }

    #if canImport(SQLite3)
    func testFirstRunThroughDaybookReviewAskAndPriceBook() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("daybook.sqlite"))
        let line = ChatInput(text: "Bought 2L milk for 410 and bread for 150", day: day, format: format)
        let review = try await store.send(line, suggest: true)
        XCTAssertEqual(Daybook(review).day(day).pending, 1)
        let draft = try XCTUnwrap(review.messages.first?.proposal)
        let waiting = try await store.confirmProposal(draft)
        XCTAssertEqual(Daybook(waiting).day(day).pending, 2)
        XCTAssertEqual(Daybook(waiting).day(day).totals, [:])
        let first = try await store.confirmCurrency(usd)
        XCTAssertEqual(Daybook(first).day(day).totals, [usd: 56000])
        let question = ChatInput(text: "How much did I pay for milk last time?", day: day, format: format, currency: usd)
        let asked = try await store.send(question)
        let answer = try await store.answer(for: question.id)
        let price = try XCTUnwrap(answer?.purchases.first?.unitPrice)
        XCTAssertEqual(price.minorPerUnit, 20500)
        let offer = try XCTUnwrap(DaybookLanguage.offer(ChatInput(
            text: "Is 1.5 L of milk for 300 cheaper?", day: day, format: format, currency: usd)))
        let proposed = PurchaseDraft(id: UUID(), item: offer.item, amount: offer.amount, format: format,
                                     paidDay: day, quantity: offer.quantity)
        XCTAssertEqual(proposed.unitPrice(in: usd)?.difference(from: price), -500)
        XCTAssertEqual(Daybook(asked).day(day).entries.count, 2)
        let saved = try await store.submit(proposed)
        let history = try XCTUnwrap(LedgerPriceSeries.groups(in: saved).first)
        XCTAssertEqual(history.records.count, 2)
        XCTAssertEqual(history.latest.price.minorPerUnit, 20000)
        let original = try await store.answer(for: question.id)
        XCTAssertEqual(original?.purchases.first?.unitPrice, price)
        let trend = ChatInput(text: "Is milk getting more expensive?", day: day, format: format, currency: usd)
        _ = try await store.send(trend)
        let rates = try await store.answer(for: trend.id)
        XCTAssertEqual(rates?.query.metric, .unitPrice)
        XCTAssertEqual(rates?.purchases.compactMap { $0.unitPrice?.minorPerUnit }, [20000, 20500])
        XCTAssertEqual(rates?.amounts, [:])
        let pending = try await store.addUnpriced(ChatInput(text: "Apples ?", day: day, format: format, currency: usd),
                                                  item: "Apples", quantity: nil)
        XCTAssertEqual(Daybook(pending).day(day).pending, 1)
        XCTAssertEqual(Daybook(pending).unfinished.first?.entries.first?.item, "Apples")
        XCTAssertEqual(Daybook(pending).day(day).totals, [usd: 86000])
        await store.close()
    }
    #endif
}
