#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

/// Replay actual chat turns. No teacher forcing: a follow-up sees only what
/// the store saved for the preceding messages, even after an incorrect answer.
final class RetrievalDialogueTests: XCTestCase {
    private let day = "2026-06-18"
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let details = ProcessInfo.processInfo.environment["EVERMIND_RETRIEVAL_DETAILS"] == "1"

    func testDevelopmentDialogues() async throws {
        try await evaluate("RetrievalDevelopment", minimumExact: 249)
    }

    func testHoldoutDialogues() async throws {
        try await evaluate("RetrievalHoldout", minimumExact: 156)
    }

    func testFreshDialogues() async throws {
        try await evaluate("RetrievalFresh", minimumExact: 120)
    }

    private let secondVocabulary = [
        "chai", "train ticket", "groceries", "internet", "gym", "petrol", "books", "taxi", "cinema",
        "phone bill", "pharmacy", "rice", "water", "takeaway", "laundry"
    ]

    func testUnfamiliarItems() async throws {
        try await evaluate("RetrievalUnfamiliar", minimumExact: 96, items: secondVocabulary)
    }

    /// Separate generalization measurement. Always enforce the same source,
    /// arithmetic, restart, no-drafts and no-mutations invariants.
    func testLockedDialogues() async throws {
        try await evaluate("RetrievalLocked", minimumExact: 86, items: secondVocabulary)
    }

    private struct Turn {
        let group: String
        let text: String
        let expected: SpendingQuery
    }

    private enum Failure: Error {
        case invalidFixture(String), unsafeRoute(String), unfoundedAnswer(String)
    }

    /// Independent date key for the fixture Thursday. Every upper bound is exclusive.
    private func scope(_ items: String, _ period: String, vocabulary: [String]) throws -> SpendingQuery.Scope {
        let bounds: (String?, String?)
        switch period {
        case "*": bounds = (nil, nil)
        case "today": bounds = ("2026-06-18", "2026-06-19")
        case "yesterday": bounds = ("2026-06-17", "2026-06-18")
        case "thisWeek": bounds = ("2026-06-15", "2026-06-19")
        case "lastWeek": bounds = ("2026-06-08", "2026-06-15")
        case "thisMonth": bounds = ("2026-06-01", "2026-06-19")
        case "lastMonth": bounds = ("2026-05-01", "2026-06-01")
        case "thisYear": bounds = ("2026-01-01", "2026-06-19")
        case "last7": bounds = ("2026-06-12", "2026-06-19")
        default: throw Failure.invalidFixture(period)
        }
        let names = items.components(separatedBy: ",")
        guard items == "*" || names.allSatisfy({ vocabulary.contains($0) }) else {
            throw Failure.invalidFixture(items)
        }
        return .init(items: items == "*" ? .all : .named(names), from: bounds.0, until: bounds.1)
    }

    private func load(_ name: String, vocabulary: [String]) throws -> [[Turn]] {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: RetrievalDialogueTests.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "tsv"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        var groups = [[Turn]]()
        var seen = Set<String>()
        for line in lines {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 7, !f[0].isEmpty, !f[1].isEmpty, let metric = SpendingQuery.Metric(rawValue: f[2]) else {
                throw Failure.invalidFixture(String(line))
            }
            let expected: SpendingQuery
            if metric == .clarify {
                guard f.dropFirst(3).allSatisfy({ $0 == "-" }) else { throw Failure.invalidFixture(String(line)) }
                expected = .clarification
            } else {
                let main = try scope(f[3], f[4], vocabulary: vocabulary)
                guard metric == .compare || (f[5] == "-" && f[6] == "-") else {
                    throw Failure.invalidFixture(String(line))
                }
                let other = metric == .compare ? try scope(f[5], f[6], vocabulary: vocabulary) : nil
                expected = SpendingQuery(items: main.items, from: main.from, until: main.until,
                                         metric: metric, against: other)
            }
            if groups.last?.last?.group != f[0] {
                guard seen.insert(f[0]).inserted else { throw Failure.invalidFixture(f[0]) }
                groups.append([])
            }
            groups[groups.count - 1].append(Turn(group: f[0], text: f[1], expected: expected))
        }
        guard lines.count >= 100, groups.count > 1 else { throw Failure.invalidFixture(name) }
        return groups
    }

    private let vocabulary = ["coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel", "lunch",
                              "dinner", "rent", "eggs", "milk powder", "apples", "parking"]

    /// Set up one ledger through real receipt submission, then close before
    /// copying it. Each dialogue gets the same seed and a fresh message history.
    private func seed(_ file: URL, vocabulary: [String]) async throws -> [Purchase] {
        let store = try LedgerStore(url: file)
        let days = ["2025-12-31", "2026-01-01", "2026-05-01", "2026-05-31", "2026-06-01",
                    "2026-06-08", "2026-06-11", "2026-06-12", "2026-06-14", "2026-06-15",
                    "2026-06-16", "2026-06-17", "2026-06-18"]
        var amounts = [UUID: Int64]()
        for (date, paidDay) in days.enumerated() {
            for (item, label) in vocabulary.enumerated() where (date + item) % 3 == 0 || date == 11 {
                let cents = 100 + ((item * 701 + date * 197) % 2589)
                let price = String(format: "%d.%02d", cents / 100, cents % 100)
                let draft = PurchaseDraft(id: UUID(), item: label, amount: price, format: format, paidDay: paidDay)
                amounts[draft.id] = Int64(cents)
                _ = try await store.submit(draft)
            }
        }
        let snapshot = try await store.confirmCurrency(usd)
        await store.close()
        guard snapshot.purchases.count == amounts.count, snapshot.purchases.allSatisfy({
            $0.amountMinor == amounts[$0.id] && $0.currency == usd
        }) else { throw Failure.invalidFixture("seed") }
        return snapshot.purchases
    }

    private func labels(_ names: [String]?) -> Set<String>? {
        names.map { Set($0.map(ItemName.identity)) }
    }

    private func matches(_ actual: SpendingQuery.Scope?, _ expected: SpendingQuery.Scope?) -> Bool {
        guard let actual, let expected else { return actual == expected }
        return labels(actual.query.namedItems) == labels(expected.query.namedItems)
            && actual.from == expected.from && actual.until == expected.until
    }

    /// Independently select receipts and calculate the value for the parsed
    /// scope. A correct scope is scored separately. Even a misunderstood
    /// question must never display an unverified amount or source revision.
    private func verify(_ report: SpendingReport, query: SpendingQuery, seed: [Purchase],
                        snapshot: LedgerSnapshot, tag: String) throws {
        let keys = labels(query.namedItems)
        let inRange: (String) -> Bool = { day in
            (query.from ?? "") <= day && day < (query.until ?? "9999-12-31")
        }
        // Seed has no edits. Descending revision breaks same-day ties by receipt order.
        let all = seed.filter { row in
            inRange(row.paidDay) && (keys?.contains(ItemName.identity(row.item)) ?? true)
        }.sorted { ($0.paidDay, $0.revision) > ($1.paidDay, $1.revision) }
        let absent = (keys ?? []).subtracting(all.map { ItemName.identity($0.item) })
        let unfinished = snapshot.messages.filter { $0.unfinished && inRange($0.input.day) }.count
        let selected: [Purchase]
        switch query.metric {
        case .latest: selected = Array(all.prefix(1))
        case .first: selected = Array(all.suffix(1))
        case .largest, .smallest:
            let prices = all.map(\.amountMinor)
            let extreme = query.metric == .largest ? prices.max() : prices.min()
            selected = all.filter { $0.amountMinor == extreme }
        default: selected = all
        }
        let sum = selected.reduce(Int64(0)) { $0 + $1.amountMinor }
        let totals = selected.isEmpty ? [:] : [usd: sum]
        var amounts = totals
        if !selected.isEmpty {
            switch query.metric {
            case .count, .exists: amounts = [:]
            case .largest, .smallest: amounts = [usd: selected[0].amountMinor]
            case .average:
                // Small, bounded synthetic receipts allow an independent rounding oracle.
                amounts = [usd: Int64((Double(sum) / Double(selected.count)).rounded(.toNearestOrEven))]
            default: break
            }
        }
        guard report.isHistorical, report.query == query, report.purchases == selected,
              report.totals == totals, report.amounts == amounts, labels(report.missing) == absent,
              report.priceCards.isEmpty, report.pending.isEmpty, report.unfinishedCount == unfinished
        else { throw Failure.unfoundedAnswer(tag) }

        var delta = [LedgerCurrency: Int64]()
        if let against = query.against {
            guard let other = report.comparison, other.checkpoint == report.checkpoint else {
                throw Failure.unfoundedAnswer(tag)
            }
            try verify(other, query: against.query, seed: seed, snapshot: snapshot, tag: tag)
            if report.isComplete, other.isComplete, !selected.isEmpty, let before = other.totals[usd] {
                delta[usd] = sum - before
            }
        } else if report.comparison != nil {
            throw Failure.unfoundedAnswer(tag)
        }
        guard report.differences == delta else { throw Failure.unfoundedAnswer(tag) }
    }

    private struct Score {
        var total = 0, exact = 0, wrong = 0, missed = 0, correctOperation = 0
        var clarified = 0, correctClarifications = 0, needed = 0
        mutating func add(_ correct: Bool, actual: SpendingQuery?, expected: SpendingQuery) {
            total += 1
            if actual?.metric == expected.metric { correctOperation += 1 }
            if expected.metric == .clarify { needed += 1 }
            if actual?.metric == .clarify { clarified += 1 }
            if correct {
                exact += 1
                if expected.metric == .clarify { correctClarifications += 1 }
            } else if actual == nil || actual?.metric == .clarify { missed += 1 }
            else { wrong += 1 }
        }

        func printSummary(_ name: String, _ subset: String) {
            let answeredCorrectly = exact - correctClarifications
            print("\(name) \(subset) n=\(total) exact=\(exact) wrong=\(wrong) missed=\(missed) " +
                  "clarified=\(clarified)/\(total) appropriate=\(correctClarifications)/\(needed) " +
                  "answerPrecision=\(answeredCorrectly)/\(answeredCorrectly + wrong) " +
                  "answerRecall=\(answeredCorrectly)/\(total - needed) operation=\(correctOperation)/\(total)")
        }
    }

    private func evaluate(_ name: String, minimumExact: Int, items: [String]? = nil) async throws {
        let labels = items ?? vocabulary
        let groups = try load(name, vocabulary: labels)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("seed.sqlite")
        let purchases = try await seed(original, vocabulary: labels)
        var overall = Score(), initial = Score(), followUp = Score()

        for (index, group) in groups.enumerated() {
            let file = folder.appendingPathComponent("chat-\(index).sqlite")
            try FileManager.default.copyItem(at: original, to: file)
            let store = try LedgerStore(url: file)
            let chat = try await store.newChat().activeChatID
            var saved = [(UUID, SpendingReport?)]()
            for (position, turn) in group.enumerated() {
                let tag = "\(name) \(turn.group).\(position + 1)"
                let input = ChatInput(text: turn.text, day: day, format: format, currency: usd, chatID: chat)
                let state = try await store.send(input, suggest: true)
                let message = try XCTUnwrap(state.currentChatMessages.last)
                guard message.id == input.id, message.input == input, message.parts.isEmpty,
                      message.proposal == nil, message.suggestionAttempt == nil, message.prediction == nil,
                      message.attempt == nil, state.purchases == purchases, state.pending.isEmpty,
                      state.waitingForPrice.isEmpty, state.editHistory.isEmpty
                else { throw Failure.unsafeRoute("\(tag) \(turn.text)") }
                let actual = message.query
                if let query = actual {
                    let report = try await store.answer(for: input.id)
                    if query.metric == .clarify {
                        guard report == nil else { throw Failure.unfoundedAnswer(tag) }
                    } else {
                        try verify(XCTUnwrap(report), query: query, seed: purchases, snapshot: state, tag: tag)
                    }
                    saved.append((input.id, report))
                }
                let expected = turn.expected
                let exact = actual?.metric == expected.metric && matches(actual?.scope, expected.scope)
                    && matches(actual?.against, expected.against)
                overall.add(exact, actual: actual, expected: expected)
                if position == 0 { initial.add(exact, actual: actual, expected: expected) }
                else { followUp.add(exact, actual: actual, expected: expected) }
                if details && !exact {
                    print("\(tag) \(turn.text) expected=\(expected) actual=\(String(describing: actual))")
                }
            }
            await store.close()
            let reopened = try LedgerStore(url: file)
            for (id, prior) in saved {
                let restored = try await reopened.answer(for: id)
                guard prior == restored else { throw Failure.unfoundedAnswer("Reopened \(id)") }
            }
            await reopened.close()
        }
        overall.printSummary(name, "all")
        initial.printSummary(name, "initial")
        followUp.printSummary(name, "subsequent")
        XCTAssertGreaterThanOrEqual(overall.exact, minimumExact)
        if name == "RetrievalLocked" {
            // The first frozen run defines a regression floor, not a release target.
            XCTAssertEqual(overall.total, 120)
            XCTAssertEqual(initial.total, 60)
            XCTAssertGreaterThanOrEqual(followUp.exact, 39)
            XCTAssertGreaterThanOrEqual(overall.correctClarifications, 11)
            XCTAssertLessThanOrEqual(overall.wrong, 14)
            return
        }
        XCTAssertEqual(overall.wrong, 0)
        XCTAssertEqual(overall.correctClarifications, overall.needed)
        XCTAssertEqual(overall.clarified, overall.missed + overall.correctClarifications)
    }
}
#endif
