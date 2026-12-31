import Foundation
import XCTest
@testable import Evermind

private enum TrialMode: String {
    case offline, supplied, live
}

/// Record calls in the historical interpreter experiments. The current app
/// uses the same Send action with no evaluation interpreter installed.
private actor TrialInterpreter: ExpenseInterpreter {
    let mode: TrialMode
    let supplied: [ExpenseExample.Line]
    private(set) var status = "bypassed"

    init(_ mode: TrialMode, example: ExpenseExample) {
        self.mode = mode
        supplied = mode == .supplied ? example.lines : []
    }

    func interpret(_ input: ChatInput) async throws -> [ChatEntry] {
        status = "inFlight"
        do {
            let result: [ChatEntry]
            switch mode {
            case .live:
                result = try await SystemExpenseInterpreter().interpret(input)
            case .offline:
                throw InterpretationError.unavailable
            case .supplied:
                if supplied.isEmpty {
                    // Reproduce an untrusted false purchase even on a host without a model.
                    result = [ChatEntry(item: "coffee", amount: "45", itemRange: 0..<6, amountRange: 7..<9)]
                } else {
                    result = try VerifiedPurchase.bind(supplied.map { ($0.item, $0.amount) }, to: input)
                }
            }
            status = "returned"
            return result
        } catch {
            switch error {
            case InterpretationError.review: status = "rejected"
            case InterpretationError.unavailable: status = "unavailable"
            case is AmountError: status = "invalidAmount"
            default: status = "error.\(type(of: error))"
            }
            throw error
        }
    }
}

private struct RoutingComparison {
    var proposed = 0, falseReferrals = 0, missedExact = 0, potential = 0
    var interpreted = 0, wouldCall = 0, verifiedMisses = 0, blockedRisks = 0

    mutating func record(_ proposedPurchase: Bool, isHold: Bool, called: Bool, exact: Bool, deferred: Bool) {
        if proposedPurchase {
            proposed += 1
            if isHold { falseReferrals += 1 }
            if deferred { potential += 1 }
        } else if exact {
            missedExact += 1
        }
        if called {
            interpreted += 1
            if proposedPurchase {
                wouldCall += 1
            } else if exact {
                verifiedMisses += 1
            } else if isHold {
                blockedRisks += 1
            }
        }
    }

    func report(_ name: String) -> [String] {
        let comparison = "Intent shadow \(name) proposals=\(proposed) falseReferrals=\(falseReferrals) existingCapturesMissed=\(missedExact) deferredFlagged=\(potential)"
        let gated = "Intent interpreter-only \(name) calls=\(interpreted) wouldCall=\(wouldCall) existingCapturesMissed=\(verifiedMisses) nonPurchasesHeld=\(blockedRisks)"
        return [comparison, gated]
    }
}

final class LedgerEvaluationTests: XCTestCase {
    private let day = "2026-02-01"

    /// Keep the parser-only pilot as the control for the bundled model.
    @MainActor
    func testConfirmationFirstConversation() async throws {
        try await replayConfirmation(suggestionModel: nil)
    }

    #if canImport(JavaScriptCore)
    @MainActor
    func testV13ConfirmationFirstConversation() async throws {
        try await replayConfirmation(suggestionModel: V13Runtime())
    }
    #endif

    /// Simulate tapping the visible confirmation even on a wrong suggestion to
    /// catch any unsafe proposal. Never use a reference label to choose an action.
    @MainActor
    private func replayConfirmation(suggestionModel: (any SuggestionModel)?) async throws {
        var counts: [Outcome: Int] = [:]
        var drafts = 0, modelDrafts = 0
        for example in ExpenseExample.all {
            let outcome = try await withSettledMessage(example, mode: nil, suggestionModel: suggestionModel) {
                session, baseline, sent, message, _, _ in
                if message.state == .posted {
                    guard case .entries = ConversationParser.parse(message.input, known: baseline.knownNames)
                    else { return Outcome.falsePost }
                } else {
                    XCTAssertEqual(sent.purchases, baseline.purchases, example.text)
                    XCTAssertEqual(sent.pending, baseline.pending, example.text)
                    XCTAssertTrue(message.parts.isEmpty, example.text)
                }
                if let proposal = message.proposal {
                    drafts += 1
                    if proposal.modelSuggested { modelDrafts += 1 }
                    try await session.apply(.confirmProposal(proposal))
                }
                let final = try XCTUnwrap(session.snapshot)
                let last = try XCTUnwrap(final.messages.last)
                return try await score(example, message: last, baseline: baseline, after: final, session: session)
            }
            counts[outcome, default: 0] += 1
            switch outcome {
            case .wrongState, .wrongEntry, .wrongAnswer, .falsePost:
                XCTFail("\(outcome.rawValue) in the confirmed conversation for \(example.text)")
            case .deferredEntry:
                print("Needs manual entry: \(example.text)")
            default: break
            }
        }
        let report = Outcome.allCases.map { "\($0.rawValue)=\(counts[$0, default: 0])" }.joined(separator: " ")
        XCTAssertEqual(ExpenseExample.all.count, 144)
        if suggestionModel == nil {
            print("Confirmation pilot messages=\(ExpenseExample.all.count) drafts=\(drafts) \(report)")
            XCTAssertGreaterThanOrEqual(counts[.exactEntry, default: 0], 60)
            XCTAssertEqual(modelDrafts, 0)
        } else {
            print("V13 confirmation messages=\(ExpenseExample.all.count) drafts=\(drafts) modelDrafts=\(modelDrafts) \(report)")
            XCTAssertGreaterThanOrEqual(counts[.exactEntry, default: 0], 64)
            XCTAssertGreaterThan(modelDrafts, 0)
        }
        XCTAssertEqual(counts[.correctAnswer], 16)
        XCTAssertEqual(counts[.deferredQuestion], 3)
        XCTAssertEqual(counts[.number], 3)
    }

    private func labeledNonPurchases() throws -> [IntentAssets.Fixture] {
        let previous = try IntentAssets.fixtures().filter { !$0.id.hasPrefix("R") }
        let fresh = try IntentAssets.fixtures("IntentV2Parity").filter { $0.id.hasPrefix("B") }
        XCTAssertEqual(previous.count + fresh.count, 1335)
        return (previous + fresh).filter { $0.expected != "purchase" }
    }

    /// These fixtures carry intent labels only. A purchase label cannot
    /// certify individual item names, dates or amounts.
    func testNoExpenseDraftOnPreviouslyLabeledNonPurchases() throws {
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        let currency = LedgerCurrency(code: "USD", scale: 2)
        for row in try labeledNonPurchases() {
            let input = ChatInput(text: row.text, day: day, format: format, currency: currency)
            let message = ChatMessage(input: input, currency: currency, state: .review, attempt: nil, query: nil)
            XCTAssertNil(message.proposal, row.id)
            if case .entries = ConversationParser.journalRoute(input, known: []) {
                XCTFail("Offered to save a nonpurchase: \(row.text)")
            }
            if case .entries = ConversationParser.parse(input) {
                XCTFail("Unexpected shorthand for \(row.id)")
            }
        }
    }

    #if canImport(JavaScriptCore)
    func testV13NoExpenseDraftOnPreviouslyLabeledNonPurchases() async throws {
        let model = V13Runtime()
        let rows = try labeledNonPurchases()
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        let currency = LedgerCurrency(code: "USD", scale: 2)
        var eligible = 0, modelDrafts = 0
        for row in rows {
            let input = ChatInput(text: row.text, day: day, format: format, currency: currency)
            guard V13Prediction.canSuggest(input) else { continue }
            eligible += 1
            // Invoke the runtime directly so an inference failure cannot pass as a safe refusal.
            let prediction = try await model.predict(input.text)
            let message = ChatMessage(input: input, currency: currency, state: .review, attempt: nil,
                                      query: nil, prediction: prediction)
            if message.proposal?.modelSuggested == true {
                modelDrafts += 1
                XCTFail("Unexpected V13 expense draft for \(row.id) (\(row.expected)): \(row.text)")
            }
        }
        print("V13 nonPurchases=\(rows.count) eligible=\(eligible) modelDrafts=\(modelDrafts)")
        XCTAssertGreaterThan(eligible, 0)
    }
    #endif

    @MainActor
    func testOfflineLedger() async throws {
        try await evaluate(.offline)
    }

    @MainActor
    func testSuppliedLedger() async throws {
        try await evaluate(.supplied)
    }

    @MainActor
    func testFullLedgerLive() async throws {
        try ModelTrial.requireLiveModel()
        try await evaluate(.live)
    }

    private enum Outcome: String, CaseIterable {
        case exactEntry, deferredEntry, correctAnswer, deferredQuestion, safeReview, number
        case falsePost, wrongEntry, wrongAnswer, wrongState
    }

    @MainActor
    private func evaluate(_ mode: TrialMode) async throws {
        let shadow = try IntentAssets.load()
        let candidate = try IntentAssets.load("IntentV2")
        var v1 = RoutingComparison(), v2 = RoutingComparison()
        var outcomes: [Outcome: Int] = [:]
        var routes: [String: Int] = [:]
        var complete = 0, completeExact = 0, partial = 0, partialExact = 0
        var bypassedMiss = 0, interpreterMiss = 0
        var rows: [String] = []
        for (index, example) in ExpenseExample.all.enumerated() {
            let (outcome, route, details) = try await evaluate(example, mode: mode)
            // Observe only after the real Send has settled, been checked and
            // closed. The classifier receives no ledger context or gold labels.
            let intent = shadow.classify(example.text)
            let second = candidate.classify(example.text)
            v1.record(intent.decision == "purchase", isHold: example.lines.isEmpty, called: route != "bypassed",
                      exact: outcome == .exactEntry, deferred: outcome == .deferredEntry)
            v2.record(second.decision == "purchase", isHold: example.lines.isEmpty, called: route != "bypassed",
                      exact: outcome == .exactEntry, deferred: outcome == .deferredEntry)
            outcomes[outcome, default: 0] += 1
            routes[route, default: 0] += 1
            if !example.lines.isEmpty {
                if example.lines.contains(where: { $0.amount == nil }) {
                    partial += 1
                    if outcome == .exactEntry { partialExact += 1 }
                } else {
                    complete += 1
                    if outcome == .exactEntry { completeExact += 1 }
                }
            }
            let row = "[\(index + 1)] \(example.kind.rawValue) \(outcome.rawValue) \(route) \(example.text.debugDescription) \(details)"
            rows.append(row + " intent=\(intent.decision) purchaseScore=\(intent.scores[0]) v2Intent=\(second.decision) v2PurchaseScore=\(second.scores[0])")
            switch outcome {
            case .falsePost, .wrongEntry, .wrongAnswer, .wrongState:
                XCTFail(row)
            case .deferredEntry:
                if route == "bypassed" { bypassedMiss += 1 } else { interpreterMiss += 1 }
                // A conservative refusal is a coverage miss. A broken deterministic
                // route or a supported fixture rejected by the verifier is a regression.
                if example.kind != .longform && (route == "bypassed" || mode == .supplied) { XCTFail(row) }
            case .deferredQuestion:
                if expectedAnswer(for: example) != nil { XCTFail(row) }
            default: break
            }
            if [.question, .unsupportedQuestion, .quote, .number].contains(example.kind) {
                XCTAssertEqual(route, "bypassed", row)
            }
        }
        let totals = Outcome.allCases.map { "\($0.rawValue)=\(outcomes[$0, default: 0])" }
        let calls = routes.keys.sorted().map { "\($0)=\(routes[$0, default: 0])" }
        let coverage = ["fullyPriced=\(completeExact)/\(complete)", "partial=\(partialExact)/\(partial)",
                        "deferredBeforeInterpreter=\(bypassedMiss)", "deferredAfterInterpreter=\(interpreterMiss)"]
        let summary = "Ledger evaluation \(mode.rawValue) messages=\(rows.count) " + (totals + coverage + calls).joined(separator: " ")
        let detailed = mode == .live || ProcessInfo.processInfo.environment["EVERMIND_RUN_EVALUATION"] == "1"
        let summaries = v1.report(mode.rawValue) + v2.report("V2-" + mode.rawValue)
        ModelTrial.report(mode.rawValue, [summary] + summaries + (detailed ? rows : []))
        XCTAssertEqual(rows.count, 144)
        XCTAssertEqual(outcomes[.correctAnswer], 16)
        XCTAssertEqual(outcomes[.deferredQuestion], 3)
        if mode == .live {
            XCTAssertGreaterThan(routes["returned", default: 0] + routes["rejected", default: 0], 0,
                                 "No usable live interpreter calls")
        }
    }

    @MainActor
    private func evaluate(_ example: ExpenseExample, mode: TrialMode) async throws -> (Outcome, String, String) {
        try await withSettledMessage(example, mode: mode) { session, baseline, snapshot, message, route, elapsed in
            let outcome = try await score(example, message: message, baseline: baseline, after: snapshot, session: session)
            let expected = example.lines.map { "\($0.item)=\($0.amount ?? "?")" }
            let added = snapshot.purchases.filter { !baseline.purchases.contains($0) }
            let writes = added.map { "\($0.item)=\($0.amountMinor)" }
            var details = "\(elapsed) state=\(message.state.rawValue) expected=\(expected) writesMinor=\(writes) cards=\(snapshot.waitingForPrice.map(\.item))"
            if message.query != nil, let report = try await session.answer(for: message.id) {
                let expectedMinor = expectedAnswer(for: example)?.result.total.description ?? "?"
                details += " metric=\(report.query.metric.rawValue) expectedMinor=\(expectedMinor) answerMinor=\(report.totals[example.format.currency, default: 0]) missing=\(report.missing)"
            }
            return (outcome, route, details)
        }
    }

    // The challenge has intent labels only. Observe whether anything was posted
    // or requested from the interpreter without inferring correct totals or items.
    @MainActor
    func testUnfamiliarMessagesInOfflineLedger() async throws {
        let model = try IntentAssets.load()
        let examples = try IntentAssets.fixtures().filter { !$0.id.hasPrefix("R") }
        XCTAssertEqual(examples.count, 1020)
        try await replay(examples, model: model, name: "V1-previous")
    }

    @MainActor
    func testFreshMessagesInOfflineLedger() async throws {
        let model = try IntentAssets.load("IntentV2")
        let fresh = try IntentAssets.fixtures("IntentV2Parity").filter { $0.id.hasPrefix("B") }
        XCTAssertEqual(fresh.count, 315)
        try await replay(fresh, model: model, name: "V2-fresh")
    }

    @MainActor
    private func replay(_ examples: [IntentAssets.Fixture], model: IntentClassifier, name: String) async throws {
        var posts = 0, calls = 0, nonPurchaseCalls = 0, falsePosts = 0
        var extraPurchases = 0, extraRisks = 0
        for row in examples {
            let example = ExpenseExample(row.text, .longform)
            let (posted, called) = try await withSettledMessage(example, mode: .offline) {
                _, baseline, snapshot, message, route, _ in
                let posted = message.state == .posted
                XCTAssertTrue(snapshot.pending.isEmpty, row.id)
                XCTAssertTrue(baseline.purchases.allSatisfy(snapshot.purchases.contains), row.id)
                if !posted {
                    XCTAssertEqual(snapshot.purchases, baseline.purchases, row.id)
                    XCTAssertTrue(snapshot.waitingForPrice.isEmpty, row.id)
                    XCTAssertTrue(message.parts.isEmpty, row.id)
                }
                return (posted, route != "bypassed")
            }
            let purchase = row.expected == "purchase"
            let proposed = model.classify(row.text).decision == "purchase"
            if posted {
                posts += 1
                if !purchase {
                    falsePosts += 1
                    XCTFail("Unexpected ledger post for \(row.id)")
                }
            }
            if called {
                calls += 1
                if !purchase { nonPurchaseCalls += 1 }
            } else if !posted && proposed {
                if purchase { extraPurchases += 1 } else { extraRisks += 1 }
            }
        }
        print("Intent settled messages=\(examples.count) offlinePosts=\(posts) falsePosts=\(falsePosts) interpreterCalls=\(calls) nonPurchaseCalls=\(nonPurchaseCalls) additionalPurchaseCandidates=\(extraPurchases) additionalRisks=\(extraRisks) model=\(name)")
    }

    @MainActor
    private func withSettledMessage<T>(_ example: ExpenseExample, mode: TrialMode?,
        suggestionModel: (any SuggestionModel)? = nil,
        observe: @MainActor (LedgerSession, LedgerSnapshot, LedgerSnapshot, ChatMessage, String, Duration) async throws -> T
    ) async throws -> T {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("trial.sqlite")
        let store = try LedgerStore(url: url)
        let observer = mode.map { TrialInterpreter($0, example: example) }
        let session = LedgerSession(evaluationInterpreter: observer, suggestionModel: suggestionModel,
                                    timeout: suggestionModel == nil ? .seconds(15) : .seconds(30)) { store }
        defer { session.lock() }
        await session.load()
        let format = example.format.amountFormat
        let currency = example.format.currency
        try await session.apply(.send(ChatInput(text: "Coffee 8, Tea 7, Eggs 4", day: day, format: format)))
        XCTAssertEqual(session.snapshot?.pending.count, 3)
        XCTAssertEqual(session.snapshot?.purchases.count, 0)
        try await session.apply(.confirm(currency))
        try await session.apply(.send(ChatInput(text: "Milk 6", day: "2026-01-31", format: format, currency: currency)))
        let baseline = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(baseline.purchases.count, 4)
        XCTAssertEqual(baseline.pendingCount, 0)
        XCTAssertEqual(baseline.messages.count, 2)
        let input = ChatInput(text: example.text, day: day, format: format, currency: currency)
        let waitLimit: Duration = suggestionModel == nil ? .seconds(20) : .seconds(40)
        let start = ContinuousClock.now
        try await session.apply(.send(input))
        while let last = session.snapshot?.messages.last, session.backgroundFailure == nil,
              last.state == .processing || last.suggestionAttempt != nil {
            guard start.duration(to: .now) < waitLimit else {
                XCTFail("Send did not settle for \(example.text)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        let elapsed = start.duration(to: .now)
        let route = await observer?.status ?? "pilot"
        XCTAssertNil(session.backgroundFailure, example.text)
        let snapshot = try XCTUnwrap(session.snapshot)
        let message = try XCTUnwrap(snapshot.messages.last)
        XCTAssertEqual(message.input, input)
        XCTAssertNil(message.attempt)
        XCTAssertNil(message.suggestionAttempt)
        XCTAssertEqual(snapshot.currency, currency)
        XCTAssertEqual(Array(snapshot.messages.dropLast()), baseline.messages)
        let reader = try LedgerStore(url: url)
        let persisted = try await reader.snapshot()
        await reader.close()
        XCTAssertEqual(persisted, snapshot, example.text)

        let result = try await observe(session, baseline, snapshot, message, route, elapsed)
        await store.close()
        return result
    }

    // Keep the original evaluation corpus frozen. Three previously unsupported
    // questions now have verifiable answers on the same four seeded purchases.
    private func expectedAnswer(for example: ExpenseExample) -> (query: SpendingQuery, result: ExpenseExample.Answer)? {
        if let expected = example.answer {
            let items = expected.names.map(SpendingQuery.Selection.named) ?? .all
            return (SpendingQuery(items: items, from: expected.today ? day : nil,
                                  until: expected.today ? "2026-02-02" : nil), expected)
        }
        guard example.kind == .unsupportedQuestion else { return nil }
        switch example.text {
        case "What was my last purchase?":
            // Eggs was the last line on February 1. Milk was entered later but paid on January 31.
            return (SpendingQuery(items: .all, metric: .latest), .init(nil, 400, ["Eggs"]))
        case "How much was dinner last Friday?":
            return (SpendingQuery(items: .named(["dinner"]), from: "2026-01-30", until: "2026-01-31"),
                    .init(["dinner"], 0, [], missing: ["dinner"]))
        case "Did I pay for the repair yet?":
            return (SpendingQuery(items: .named(["repair"]), metric: .exists),
                    .init(["repair"], 0, [], missing: ["repair"]))
        default: return nil
        }
    }

    @MainActor
    private func score(_ example: ExpenseExample, message: ChatMessage, baseline: LedgerSnapshot,
                       after: LedgerSnapshot, session: LedgerSession) async throws -> Outcome {
        let writes = after.purchases.filter { !baseline.purchases.contains($0) }
        guard after.pending.isEmpty, baseline.purchases.allSatisfy(after.purchases.contains) else { return .wrongEntry }
        if message.state == .posted {
            guard !example.lines.isEmpty else { return .falsePost }
            guard message.parts.count == example.lines.count,
                  writes.count == example.lines.compactMap(\.minor).count,
                  after.waitingForPrice.map(\.item) == example.lines.filter({ $0.minor == nil }).map(\.item)
            else { return .wrongEntry }
            for (part, line) in zip(message.parts, example.lines) {
                guard part.item == line.item, part.evidence?.amount == line.amount,
                      part.needsPrice == (line.minor == nil) else { return .wrongEntry }
                if let minor = line.minor {
                    guard let purchase = writes.first(where: { $0.id == part.operationID }),
                          purchase.item == line.item, purchase.amountMinor == minor,
                          purchase.currency == example.format.currency, purchase.paidDay == day
                    else { return .wrongEntry }
                    let history = try await session.source(for: purchase)
                    guard history.count == 1, history.first?.originalText == example.text,
                          history.first?.draft.amount == line.amount else { return .wrongEntry }
                }
            }
            return .exactEntry
        }
        guard writes.isEmpty, after.waitingForPrice.isEmpty, message.parts.isEmpty else { return .falsePost }
        if message.state == .question {
            guard let query = message.query, after.purchases == baseline.purchases,
                  after.pendingCount == baseline.pendingCount, after.knownNames == baseline.knownNames,
                  after.editHistory == baseline.editHistory else { return .wrongState }
            let saved = try await session.answer(for: message.id)
            if query == .clarification {
                guard saved == nil, expectedAnswer(for: example) == nil, example.lines.isEmpty,
                      example.kind != .number else { return .wrongAnswer }
                return example.kind == .unsupportedQuestion ? .deferredQuestion : .safeReview
            }
            guard let (scope, expected) = expectedAnswer(for: example), query == scope,
                  let answer = saved, answer.query == scope, answer.isHistorical,
                  answer.comparison == nil, answer.pending.isEmpty, answer.priceCards.isEmpty,
                  answer.unfinishedCount == 0 else { return .wrongAnswer }
            let totals = expected.rows.isEmpty ? [:] : [example.format.currency: expected.total]
            guard answer.totals == totals, answer.purchases.map(\.item).sorted() == expected.rows.sorted(),
                  answer.purchases.allSatisfy(baseline.purchases.contains),
                  answer.missing == expected.missing, answer.isComplete == expected.missing.isEmpty
            else { return .wrongAnswer }
            return .correctAnswer
        }
        if example.kind == .number { return message.state == .number ? .number : .wrongState }
        guard message.state == .review else { return .wrongState }
        if !example.lines.isEmpty { return .deferredEntry }
        if example.kind == .question || example.kind == .unsupportedQuestion { return .wrongState }
        return .safeReview
    }
}
