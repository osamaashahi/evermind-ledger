import Foundation
@testable import QueryLedger

extension CorrectionQuery {
    private struct Example: Encodable {
        let features: [[String]]
        let gold: Int
    }

    /// Teacher forcing is confined to fitting. The model sees neither
    /// group IDs nor reference frames when constructing choices.
    func export(_ source: String, to file: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        for chat in try Corpus.train.read(from: source) {
            var memory = QuestionMemory()
            for turn in chat {
                let space = Self.prepare(turn.input, memory: &memory, lexicon: CrossFit.vocabulary)
                let choices = CorrectionChoices(space: space, base: base)
                let gold = choices.frames.firstIndex(of: turn.answer) ?? -1
                data.append(try encoder.encode(Example(features: choices.features, gold: gold)))
                data.append(10)
                memory.recordCorrection(turn.answer, from: space, unresolved: choices.scope.unresolved)
            }
        }
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    func score(_ files: [String], control: Bool) throws {
        for file in files {
            let split = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
            for chat in try Corpus.train.read(from: file) {
                var memory = QuestionMemory()
                for (i, turn) in chat.enumerated() {
                    let actual: Frame
                    if control {
                        actual = base.turn(turn.input, memory: &memory, lexicon: CrossFit.vocabulary).0
                    } else {
                        actual = self.turn(turn.input, memory: &memory, lexicon: CrossFit.vocabulary)
                    }
                    let gold = turn.answer
                    let loss = Replay.scopeLoss(gold, actual)
                    let outcome: String
                    if actual == gold { outcome = actual == .clarify ? "refused" : "correct" }
                    else if actual == .clarify { outcome = "missed" }
                    else if gold == .clarify { outcome = "unsupported" }
                    else if actual.op != gold.op { outcome = "operation" }
                    else if actual.primary.names != gold.primary.names || actual.other?.names != gold.other?.names {
                        outcome = "items"
                    } else { outcome = "dates" }
                    print(([split, turn.group, String(i), outcome] + loss).joined(separator: "\t"))
                }
            }
        }
    }
}
