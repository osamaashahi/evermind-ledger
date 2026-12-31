import Foundation
@testable import QueryLedger

extension CorrectionQuery {
    /// This audit runs only after freezing. Reconstruct the candidate set
    /// with the chosen model's own history. Contrast to a second history
    /// using the first allowed option with no learned weights.
    func audit(_ sets: [Corpus]) throws {
        let untrained = try CorrectionQuery("guard")
        let folder = "\(output)/q5"
        let replay = try String(contentsOfFile: "\(folder)/results.tsv.turns", encoding: .utf8)
            .split(separator: "\n").map { $0.components(separatedBy: "\t") }.filter { $0[1] == "correct" }
        var index = 0
        var rows = ["dataset\tturns\texact\tguardExact\tgains\tlosses\tmissingFirst\tmissingLater\tdeclined\tmisranked\tunsupported"]
        for corpus in sets {
            let lexicon = Lexicon(corpus.labels)
            var n = 0, exact = 0, control = 0, gains = 0, losses = 0
            var absent = 0, later = 0, declined = 0, wrong = 0, unsafe = 0
            for (number, chat) in try corpus.read().enumerated() {
                var memory = QuestionMemory(), baseline = QuestionMemory()
                var failed = false
                for (position, turn) in chat.enumerated() {
                    let space = Self.prepare(turn.input, memory: &memory, lexicon: lexicon)
                    let choices = CorrectionChoices(space: space, base: base)
                    let fitted = choose(choices)
                    memory.recordCorrection(fitted, from: space, unresolved: choices.scope.unresolved)
                    let other = untrained.turn(turn.input, memory: &baseline, lexicon: lexicon)
                    let gold = turn.answer
                    let items = fitted.primary.names == gold.primary.names && fitted.other?.names == gold.other?.names
                    let dates = fitted.primary.dates == gold.primary.dates && fitted.other?.dates == gold.other?.dates
                    let expected = [corpus.rawValue, "correct", String(number), String(position),
                                    gold.op.rawValue, fitted.op.rawValue, fitted == gold ? "1" : "0",
                                    items ? "1" : "0", dates ? "1" : "0"] + Replay.scopeLoss(gold, fitted)
                    guard index < replay.count, replay[index] == expected else {
                        throw LabError.invalid("Q5 audit disagrees with replay at \(index)")
                    }
                    n += 1
                    index += 1
                    if other == gold { control += 1 }
                    if fitted == gold {
                        exact += 1
                        if other != gold { gains += 1 }
                        continue
                    }
                    if other == gold { losses += 1 }
                    if gold == .clarify { unsafe += 1 }
                    else if !choices.frames.contains(gold) {
                        if failed { later += 1 } else { absent += 1 }
                    } else if fitted == .clarify { declined += 1 }
                    else { wrong += 1 }
                    failed = true
                }
            }
            let counts = [n, exact, control, gains, losses, absent, later, declined, wrong, unsafe]
            rows.append(([corpus.rawValue] + counts.map(String.init)).joined(separator: "\t"))
        }
        guard index == replay.count else { throw LabError.invalid("Incomplete Q5 audit") }
        try (rows.joined(separator: "\n") + "\n").write(toFile: "\(folder)/coverage.tsv", atomically: true, encoding: .utf8)
    }
}
