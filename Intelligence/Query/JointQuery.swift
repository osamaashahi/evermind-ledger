import Foundation
@testable import QueryLedger

struct JointQuery {
    static let path = "\(output)/q3"
    let model: QueryModel

    init(_ file: String) throws {
        model = try QueryModel.load(file, expected: 3)
    }

    static func fit(to file: String) throws {
        let training = try Corpus.train.read(from: "\(path)/train.tsv")
        let model = QueryModel.fit(training, lexicon: CrossFit.vocabulary, epochs: 16, joint: true)
        try model.save(file)
    }

    func decide(_ space: JointSpace, ranking: Ranking) -> Frame {
        let e = space.evidence
        if space.command { return e.reference ?? .clarify }
        if !space.constraints.isDisjoint(with: ["noAntecedent", "unboundNumber", "paymentMethod",
                                                  "attribution", "invalidRemoval", "unit"]) { return .clarify }
        if let native = e.reference, native != .clarify, e.unseenReference,
           space.constraints.isEmpty, e.history.last == nil {
            let names = Set(native.primary.names + (native.other?.names ?? []))
            let named = !Set(e.tokens).isDisjoint(with: ["on", "for"])
            let mixed = !Set(e.tokens).isDisjoint(with: ["and", "or", "plus"])
                && !names.isDisjoint(with: e.mentions) && !names.isSubset(of: e.mentions)
            if (named && e.mentions.isEmpty && !e.tokens.contains("everything")) || mixed {
                return native
            }
        }
        return ranking.best
    }

    func predict(_ input: ChatInput, history: History, lexicon: Lexicon) -> Frame {
        let space = JointSpace(input, history: history, lexicon: lexicon)
        return decide(space, ranking: model.rank(space))
    }

    func validate() throws {
        let tuning = try Corpus.train.read(from: "\(Self.path)/tune.tsv")
        let lexicon = CrossFit.vocabulary
        var counts = Metrics()
        var absent = 0, total = 0, correct = 0
        for dialogue in tuning {
            var history = History()
            for (i, turn) in dialogue.enumerated() {
                let space = JointSpace(turn.input, history: history, lexicon: lexicon)
                let ranking = model.rank(space)
                let answer = decide(space, ranking: ranking)
                history.append(answer)
                counts.record(expected: turn.answer, actual: answer, baseline: ranking.best, first: i == 0)
                total += 1
                if !ranking.frames.contains(turn.answer) { absent += 1 }
                if answer == turn.answer { correct += 1 }
                else if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                    let native = space.evidence.reference?.description ?? "nil"
                    let diff = String(format: "%.1f", ranking.margin)
                    print("error \(turn.input.text) | \(turn.answer) vs \(answer) " +
                          "| raw \(ranking.best) gap=\(diff) native=\(native) \(space.constraints.sorted())")
                }
            }
        }
        print("Q3 validation \(correct)/\(total) unreachable=\(absent)")
        print(Metrics.header)
        print(counts.row)
    }
}
