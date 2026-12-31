import Foundation
@testable import QueryLedger

extension JointQuery {
    /// Exercise the search space separately from the learned choices. A
    /// fluent response cannot recover an operand missing from the search.
    func check() throws {
        let lexicon = Lexicon(["paper clips", "glue", "binding"])
        func space(_ text: String, _ history: History = History()) -> JointSpace {
            let input = ChatInput(text: text, day: "2024-03-01", format: Corpus.format, currency: Corpus.currency)
            return JointSpace(input, history: history, lexicon: lexicon)
        }
        func decision(_ text: String, _ history: History = History()) -> Frame {
            let s = space(text, history)
            return decide(s, ranking: model.rank(s))
        }
        func require(_ s: JointSpace, _ frame: Frame) throws {
            let frames = s.programs.map(\.frame)
            guard Set(frames).count == frames.count, frames.contains(.clarify),
                  frames.contains(frame), !frames.contains(where: { $0.primary == $0.other }) else {
                throw LabError.invalid("Invalid joint search for \(s.input.text)")
            }
        }
        let yesterday = Window(start: "2024-02-29", end: "2024-03-01")
        let today = Window(start: "2024-03-01", end: "2024-03-02")
        let clips = Selection(["paper clips"], yesterday)
        let glue = Selection(["glue"], yesterday)
        let both = Selection(["paper clips", "glue"], yesterday)
        let answer = decision("How much did I spend on paper clips yesterday?")
        guard answer == Frame(.total, clips) else { throw LabError.invalid("Label or leap day lost") }
        var history = History()
        history.append(answer)
        guard decision("How many payments?", history) == Frame(.count, clips) else {
            throw LabError.invalid("Lost single selection")
        }
        history.append(Frame(.total, glue))
        try require(space("The two together?", history), Frame(.total, both))
        let pair = Frame(.compare, clips, glue)
        try require(space("Can we compare them?", history), pair)
        history.append(pair)
        try require(space("Move glue to today.", history), Frame(.compare, clips, Selection(glue.names, today)))
        try require(space("Use binding on the left.", history), Frame(.compare, Selection(["binding"], yesterday), glue))
        history.append(Frame(.list, both))
        try require(space("Take out the glue.", history), Frame(.list, clips))
        let reverse = Frame(.compare, glue, clips)
        history.append(Frame(.total, both), mentions: ["glue", "paper clips"])
        try require(space("Compare both items.", history), reverse)
        history.append(Frame(.list, both))
        guard history.order == ["glue", "paper clips"] else { throw LabError.invalid("Lost presentation order") }
        history.append(.clarify)
        guard history.order.isEmpty else { throw LabError.invalid("Leaked item order") }
        guard decision("What about those?", history) == .clarify,
              decision("How much on glue by card?") == .clarify,
              decision("Which purchases were above 42?") == .clarify,
              decision("/spent glue") == Frame(.total, Selection(["glue"], .all)) else {
            throw LabError.invalid("Stale context, unsupported filter or changed command")
        }
        let partial = decision("How much did I spend on glue and tape?")
        guard partial == .clarify || partial == Frame(.total, Selection(["glue", "tape"], .all)) else {
            throw LabError.invalid("Missing label dropped")
        }
        print("Q3 search, command, scope and safety checks passed.")
    }
}
