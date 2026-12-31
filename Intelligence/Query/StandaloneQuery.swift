import Foundation
@testable import QueryLedger

/// Isolate the first request. Later turns can depend on implied items and dates.
enum StandaloneQuery {
    static let path = "\(output)/standalone"

    static func fit() throws {
        let chats = try Corpus.train.read(from: "\(RecoveryQuery.path)/train.tsv")
        let examples = chats.map { [$0[0]] }
        guard examples.count == 3756 else { throw LabError.invalid("Unexpected Q4 training split") }
        let fits = [9301, 7289, 5617].map { seed in
            QueryModel.fit(examples, lexicon: CrossFit.vocabulary, epochs: 16,
                           joint: true, repair: true, seed: UInt64(seed))
        }
        try QueryModel.average(fits).save("\(path)/weights.json")
    }

    static func score() throws {
        let trained = try RecoveryQuery("\(path)/weights.json")
        let frozen = try RecoveryQuery("\(root)/Q4/weights.json")
        let examples = try Corpus.train.read(from: "\(RecoveryQuery.path)/train.tsv")
        let seen = Set(examples.map { Lexicon.tokens($0[0].input.text) })
        var report = ["set\troute\t" + Metrics.header]
        func evaluate(_ name: String, _ chats: [[Turn]], _ labels: [String]) throws {
            let vocabulary = Lexicon(labels)
            var app = Metrics(), control = Metrics(), single = Metrics()
            for chat in chats {
                let turn = chat[0]
                guard !seen.contains(Lexicon.tokens(turn.input.text)) else {
                    throw LabError.invalid("Overlapping training question in \(name), \(turn.group)")
                }
                let current = parse(turn.input, history: History(), known: Set(labels.filter { $0.contains(" ") }))
                let space = RepairSpace(turn.input, memory: QuestionMemory(), lexicon: vocabulary)
                let previous = frozen.decide(space, frozen.model.rank(space))
                let candidate = trained.decide(space, trained.model.rank(space))
                app.record(expected: turn.answer, actual: current, baseline: current, first: true)
                control.record(expected: turn.answer, actual: previous, baseline: current, first: true)
                single.record(expected: turn.answer, actual: candidate, baseline: current, first: true)
                if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1", candidate != turn.answer {
                    print(name, turn.group, turn.input.text, turn.answer, candidate)
                }
                if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1", current != turn.answer {
                    print("app", name, turn.group, turn.input.text, turn.answer, current as Any)
                }
            }
            report += ["\(name)\tapp\t" + app.row, "\(name)\tQ4\t" + control.row, "\(name)\tsingle\t" + single.row]
        }
        try evaluate("validation", Corpus.train.read(from: "\(RecoveryQuery.path)/tune.tsv"), Corpus.train.labels)
        let probe = try Corpus.train.read(from: "\(root)/Standalone/Questions.tsv")
        guard probe.allSatisfy({ $0.count == 1 }) else { throw LabError.invalid("Expected single questions") }
        try evaluate("standalone", probe, Corpus.train.labels)
        for set in Corpus.benchmarks + [.Independent, .Novel, .Public, .Recovery, .Challenge] {
            try evaluate(set.rawValue, set.read(), set.labels)
        }
        try (report.joined(separator: "\n") + "\n").write(toFile: "\(path)/results.tsv", atomically: true, encoding: .utf8)
    }
}
