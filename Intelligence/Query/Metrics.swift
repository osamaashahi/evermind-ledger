@testable import QueryLedger

/// Record turns in dialogue order, with both predictions for the same turn.
struct Metrics {
    private var turns = 0
    private var exact = 0
    private var wrongAnswers = 0
    private var nonAnswers = 0
    private var clarifications = 0
    private var missedAnswers = 0
    private var expectedClarifications = 0
    private var correctClarifications = 0
    private var operationExact = 0
    private var itemsExact = 0
    private var periodExact = 0
    private var initialTurns = 0
    private var initialExact = 0
    private var failedDialogues = 0
    private var dialogueFailed = false
    private var wins = 0
    private var losses = 0

    init() {}

    private static func matches(_ prediction: Frame?, _ expected: Frame) -> Bool {
        if expected.op == .clarify { return prediction?.op == .clarify }
        return prediction == expected
    }

    mutating func record(expected: Frame, actual: Frame?, baseline: Frame?, first: Bool) {
        let correct = Self.matches(actual, expected)
        let baselineCorrect = Self.matches(baseline, expected)
        turns += 1
        if correct { exact += 1 }
        if correct && !baselineCorrect { wins += 1 }
        if !correct && baselineCorrect { losses += 1 }

        if first {
            initialTurns += 1
            if correct { initialExact += 1 }
            dialogueFailed = false
        }
        if !correct && !dialogueFailed {
            failedDialogues += 1
            dialogueFailed = true
        }

        let answerable = expected.op != .clarify
        if !answerable {
            expectedClarifications += 1
            if correct { correctClarifications += 1 }
        }
        if actual?.op == expected.op { operationExact += 1 }

        // Both forms of abstention miss an answerable turn. Only an explicit
        // clarification can be correct on an unsupported question.
        guard let actual, actual.op != .clarify else {
            if actual == nil { nonAnswers += 1 } else { clarifications += 1 }
            if answerable { missedAnswers += 1 }
            return
        }
        if !correct { wrongAnswers += 1 }
        guard answerable else { return }
        if actual.primary.names == expected.primary.names && actual.other?.names == expected.other?.names {
            itemsExact += 1
        }
        if actual.primary.dates == expected.primary.dates && actual.other?.dates == expected.other?.dates {
            periodExact += 1
        }
    }

    private var columns: [(String, Int)] {
        [
            ("turns", turns),
            ("exact", exact),
            ("wrongAnswers", wrongAnswers),
            ("abstentions", nonAnswers + clarifications),
            ("nonAnswers", nonAnswers),
            ("clarifications", clarifications),
            ("missedAnswers", missedAnswers),
            ("answerables", turns - expectedClarifications),
            ("correctlyAnswered", exact - correctClarifications),
            ("expectedClarifications", expectedClarifications),
            ("correctClarifications", correctClarifications),
            ("operationExact", operationExact),
            ("answerableOperationExact", operationExact - correctClarifications),
            ("itemsExact", itemsExact),
            ("periodExact", periodExact),
            ("initialTurns", initialTurns),
            ("initialExact", initialExact),
            ("followups", turns - initialTurns),
            ("followupExact", exact - initialExact),
            ("dialogues", initialTurns),
            ("perfectDialogues", initialTurns - failedDialogues),
            ("wins", wins),
            ("losses", losses)
        ]
    }

    static var header: String { Metrics().columns.map { $0.0 }.joined(separator: "\t") }
    var row: String { columns.map { String($0.1) }.joined(separator: "\t") }
}
