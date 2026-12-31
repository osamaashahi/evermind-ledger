import Foundation
@testable import QueryLedger

extension CorrectionQuery {
    /// Examine every executable option. A different fit must not be able
    /// to bypass these checks by changing which option ranks highest.
    func checkCorrections() throws {
        let chat = UUID(), otherChat = UUID()
        let day = "2024-03-01"
        let yesterday = Window(start: "2024-02-29", end: day)
        let today = Window(start: day, end: "2024-03-02")
        func input(_ text: String, _ id: UUID) -> ChatInput {
            ChatInput(text: text, day: day, format: Corpus.format, currency: Corpus.currency, chatID: id)
        }
        for known in [["batteries", "paper"], ["batteries", "paper", "rice paper", "glass beads"]] {
            let lexicon = Lexicon(known)
            var memory = QuestionMemory()
            func inspect(_ text: String, _ expected: Selection? = nil, _ id: UUID? = nil) throws {
                let space = RepairSpace(input(text, id ?? chat), memory: memory, lexicon: lexicon)
                let choices = CorrectionChoices(space: space, base: base)
                guard choices.frames.count == Set(choices.frames).count,
                      choices.frames.count == choices.features.count,
                      choices.features.allSatisfy({ Set($0).count == $0.count }),
                      choices.frames.contains(.clarify) else { throw LabError.invalid("Malformed Q5 search") }
                for f in choices.frames where f != .clarify {
                    guard f.primary == expected, f.other == nil else {
                        throw LabError.invalid("Unsafe Q5 option for \(text) in \(known): \(f)")
                    }
                }
                let selected = choose(choices)
                memory.recordCorrection(selected, from: space, unresolved: choices.scope.unresolved)
                if let expected, !choices.frames.contains(Frame(.total, expected)) {
                    throw LabError.invalid("No correctly scoped total for \(text)")
                }
            }
            for name in ["glass beads", "rice paper"] {
                memory = QuestionMemory()
                try inspect("How much did I pay for \(name) yesterday?", Selection([name], yesterday))
                memory = QuestionMemory()
                try inspect("How much was \(name) yesterday?", Selection([name], yesterday))
                memory = QuestionMemory()
                try inspect("How much for \(name) and batteries today?", Selection([name, "batteries"], today))
                memory = QuestionMemory()
                try inspect("How much did I pay for \(name) recently?")
                try inspect("Yesterday.", Selection([name], yesterday))
            }
            memory = QuestionMemory()
            try inspect("How much was paper yesterday in cash?")
            try inspect("Use today instead.")
            try inspect("Ignore the cash filter.", Selection(["paper"], today))
            memory = QuestionMemory()
            try inspect("How much did I pay for paper yesterday in cash?")
            try inspect("Ignore cash, only card payments.")
            try inspect("How much did I spend on paper lately?")
            try inspect("Yesterday.", nil, otherChat)
            memory = QuestionMemory()
            try inspect("How much did I spend on paper lately?")
            try inspect("Never mind.")
            try inspect("Yesterday.")
            memory = QuestionMemory()
            try inspect("How much did I spend on paper recently?")
            try inspect("By recently I mean yesterday.", Selection(["paper"], yesterday))
            let correction = input("How much did I spend on batteries yesterday?", chat)
            let answer = turn(correction, memory: &memory, lexicon: lexicon)
            guard answer == Frame(.total, Selection(["batteries"], yesterday)) else {
                throw LabError.invalid("Failed to use an explicit replacement question")
            }
        }
        print("Q5 scope, counterfactual vocabulary, pending edits, cancellation and chat checks passed.")
    }
}
