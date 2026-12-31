import Foundation

/// Post-replay diagnostic only. Reconstruct the frozen verifier's candidate
/// sets under its own history. Gold is inspected only after each prediction.
extension Verifier {
    func audit(_ model: QueryModel, sets: [Corpus] = Corpus.benchmarks + [.Independent],
               path: String = CrossFit.path, file: String = "coverage", joint: JointQuery? = nil) throws {
        let variant = joint == nil ? "verified" : "joint"
        let rows = try String(contentsOfFile: "\(path)/results.tsv.turns", encoding: .utf8)
            .split(separator: "\n").map { $0.components(separatedBy: "\t") }
            .filter { $0.count == 9 && $0[1] == variant }
        var index = 0
        var output = ["set\tanswerable\tcorrect\tabsent\tdeclined\tmisranked\tunsupportedAnswered"]
        for corpus in sets {
            let lexicon = Lexicon(corpus.labels)
            var correct = 0, absent = 0, declined = 0, misranked = 0, unsupported = 0
            for (d, dialogue) in try corpus.read().enumerated() {
                var history = History()
                for (p, turn) in dialogue.enumerated() {
                    let answer: Frame, candidates: [Frame]
                    if let joint {
                        let space = JointSpace(turn.input, history: history, lexicon: lexicon)
                        answer = joint.decide(space, ranking: joint.model.rank(space))
                        candidates = space.programs.map(\.frame)
                    } else {
                        let example = VerificationCase(turn.input, history: history, lexicon: lexicon, model: model)
                        answer = decide(example)
                        candidates = example.candidates
                    }
                    history.append(answer, mentions: joint == nil ? [] : JointLanguage.mentions(turn.input, history, lexicon))
                    let expected = turn.answer
                    let names = answer.primary.names == expected.primary.names && answer.other?.names == expected.other?.names
                    let dates = answer.primary.dates == expected.primary.dates && answer.other?.dates == expected.other?.dates
                    guard index < rows.count, rows[index] == [
                        corpus.rawValue, variant, String(d), String(p), expected.op.rawValue, answer.op.rawValue,
                        answer == expected ? "1" : "0", names ? "1" : "0", dates ? "1" : "0"
                    ] else { throw LabError.invalid("Diagnostic disagrees with recorded replay") }
                    index += 1
                    if expected == .clarify {
                        if answer != .clarify { unsupported += 1 }
                    } else if answer == expected {
                        correct += 1
                    } else if !candidates.contains(expected) {
                        absent += 1
                    } else if answer == .clarify {
                        declined += 1
                    } else {
                        misranked += 1
                    }
                }
            }
            let n = correct + absent + declined + misranked
            output.append(([corpus.rawValue] + [n, correct, absent, declined, misranked, unsupported].map(String.init))
                .joined(separator: "\t"))
        }
        guard index == rows.count else { throw LabError.invalid("Incomplete diagnostic replay") }
        let report = output.joined(separator: "\n") + "\n"
        print(report, terminator: "")
        try report.write(toFile: "\(path)/\(file).tsv", atomically: true, encoding: .utf8)
    }
}
