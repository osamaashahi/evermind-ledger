import Foundation
@testable import QueryLedger

/// Model-independent invariants plus end-to-end decisions on a leap day
/// and unfamiliar ledger names. These are development checks.
extension RecoveryQuery {
    func check() throws {
        let a = UUID(), b = UUID()
        let lexicon = Lexicon(["stamps", "notebook", "ink cartridge", "straps"])
        let yesterday = Window(start: "2024-02-29", end: "2024-03-01")
        let today = Window(start: "2024-03-01", end: "2024-03-02")
        let stamps = Frame(.total, Selection(["stamps"], yesterday))
        var memory = QuestionMemory()
        func input(_ text: String, _ chat: UUID) -> ChatInput {
            ChatInput(text: text, day: "2024-03-01", format: Corpus.format, currency: Corpus.currency, chatID: chat)
        }
        func require(_ text: String, _ expected: Frame, _ chat: UUID? = nil) throws {
            let (actual, options) = turn(input(text, chat ?? a), memory: &memory, lexicon: lexicon)
            guard actual == expected, options.frames.contains(actual),
                  options.frames.count == Set(options.frames).count else {
                throw LabError.invalid("Recovery check \(text) expected \(expected), got \(actual)")
            }
        }
        try require("How much did I spend on stamps recently?", .clarify)
        guard memory.answered.last == nil, memory.pending?.names == ["stamps"] else {
            throw LabError.invalid("Pending question counted as an answer")
        }
        try require("Yesterday.", stamps)
        guard memory.pending == nil, memory.answered.earlier == nil else {
            throw LabError.invalid("Pending selection leaked into earlier answers")
        }
        try require("How many purchases?", Frame(.count, stamps.primary))
        try require("How much did I pay for notebook last week in cash?", .clarify)
        try require("Use today instead.", .clarify)
        guard memory.pending == nil, memory.answered.last == nil else {
            throw LabError.invalid("A second clarification extended the pending lifetime")
        }
        try require("What about those?", .clarify)
        memory = QuestionMemory()
        try require("How much did I pay for stamps in cash yesterday?", .clarify)
        try require("Ignore cash, all payment methods.", stamps)
        try require("How much did I pay for notebook in cash yesterday?", .clarify)
        try require("Ignore cash, only card payments.", .clarify)
        memory = QuestionMemory()
        try require("How much did I pay for stamps lately?", .clarify)
        try require("Never mind.", .clarify)
        try require("Yesterday.", .clarify)
        memory = QuestionMemory()
        try require("How much did I pay for stamps recently?", .clarify)
        try require("Yesterday.", .clarify, b)
        try require("How much did I pay for notebook today?", Frame(.total, Selection(["notebook"], today)), b)
        try require("How much did I spend on stamps lately?", .clarify, b)
        try require("How much did I spend on ink cartridge today?", Frame(.total, Selection(["ink cartridge"], today)), b)
        let next = input("How much did I pay for stamps yesterday?", a)
        let (prior, pending) = memory.context(for: next)
        guard prior.last == nil && prior.earlier == nil && pending == nil else {
            throw LabError.invalid("Cross-chat history")
        }
        try require("/spent stamps", Frame(.total, Selection(["stamps"], .all)))
        try require("Which payments were above 49?", .clarify)
        try require("How much of those were by card?", .clarify)
        print("Q4 repair, withdrawal, expiry, command, chat and calendar checks passed.")
    }
}
