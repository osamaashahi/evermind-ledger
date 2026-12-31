import Foundation
@testable import QueryLedger

/// Shared search for fitting, development rollouts and SQLite replay.
struct CorrectionChoices {
    let scope: CorrectionScope
    var frames = [Frame]()
    var features = [[String]]()

    init(space: RepairSpace, base: RecoveryQuery) {
        scope = CorrectionScope(space: space)
        let s = space.signals, e = scope.e
        let rank = base.model.rank(space)
        let q4 = base.decide(space, rank)
        if space.command || scope.forbidden {
            frames = [space.command ? q4 : .clarify]
            features = [["forced"]]
            return
        }

        let prior = scope.prior
        let old = prior?.primary
        let unknown = scope.explicitUnknown
        let named = unknown ?? e.mentions
        let all = space.base.global || s.contains("all my spending", "all spending", "all purchases",
                                                   "all my purchases", "all my expenses", "across the board")
        let previousNames = old?.names ?? scope.open?.names ?? []
        let names = named.isEmpty && !all ? previousNames : named
        let previousDate = old?.dates ?? scope.open?.dates.first ?? .all
        let date = e.dates.first ?? previousDate
        let hinted = scope.metric
        let inherited = scope.open?.metric ?? prior?.op
        var metric = hinted ?? inherited
        if scope.open != nil && s.withdrawal && !s.any("list", "total", "count", "largest", "average", "show") {
            metric = inherited ?? hinted
        }
        let sideEdit = prior?.other != nil && s.any("left", "right", "first", "second", "side", "former", "latter")
        if sideEdit && !s.any("latest", "earliest", "largest", "smallest") { metric = .compare }
        let sameGroup = Selection(names, date)
        var suggested = [Frame]()
        if let op = metric, op != .compare {
            suggested.append(Frame(op, sameGroup))
        }
        if !named.isEmpty && !previousNames.isEmpty && prior?.other == nil, let op = metric, op != .compare {
            let priorItems = Set(previousNames)
            var revised: Set<String>?
            let additions = Set(named).subtracting(priorItems)
            if s.any("include", "alongside", "add", "plus", "also") && !s.contains("add up") {
                revised = priorItems.union(named)
            } else if s.any("remove", "drop", "omit", "exclude", "minus", "subtract", "except") ||
                        s.contains("leave out", "take out", "leave off") {
                revised = priorItems.subtracting(named).union(additions)
            } else if !additions.isEmpty && s.any("swap", "replace", "switch", "instead", "change") {
                var replaced = priorItems.intersection(named)
                if s.any("keep"), let before = named.first { replaced.remove(before) }
                if !replaced.isEmpty { revised = priorItems.subtracting(replaced).union(additions) }
            }
            if let revised, !revised.isEmpty {
                suggested.insert(Frame(op, Selection(Array(revised), date)), at: 0)
            }
        }
        if metric == .compare || prior?.other != nil || e.dates.count == 2 {
            func pair(_ a: Selection, _ b: Selection) {
                if a != b { suggested.append(Frame(.compare, a, b)) }
            }
            if e.dates.count == 2 {
                let a = Selection(named.count == 2 ? [named[0]] : names, e.dates[0])
                let b = Selection(named.count == 2 ? [named[1]] : names, e.dates[1])
                if s.contains("@date first", "@date as the baseline") && e.tokens.lastIndex(of: "@date").map({
                    e.tokens.dropFirst($0 + 1).first == "first" || e.tokens.dropFirst($0 + 1).first == "as"
                }) == true { pair(b, a) } else { pair(a, b) }
            } else if let a = old, let b = prior?.other {
                let kept = s.contains("leave @item alone", "keep @item unchanged", "keep @item the same")
                let targetNames = kept ? Array(named.dropFirst()) : named
                let left = s.any("left", "former", "first") || (targetNames == a.names && targetNames != b.names)
                let right = s.any("right", "latter", "second") || (targetNames == b.names && targetNames != a.names)
                let replacement = named.filter { !a.names.contains($0) && !b.names.contains($0) }
                let changeA = left || (!replacement.isEmpty && !Set(a.names).isDisjoint(with: named))
                let changeB = right || (!replacement.isEmpty && !Set(b.names).isDisjoint(with: named))
                if s.any("reverse", "flip", "swap", "switch") && named.isEmpty && e.dates.isEmpty {
                    pair(b, a)
                } else if changeA != changeB && !s.any("both") {
                    let target = changeA ? a : b
                    let revised = Selection(replacement.isEmpty ? target.names : replacement, e.dates.first ?? target.dates)
                    pair(changeA ? revised : a, changeB ? revised : b)
                } else if a.names == b.names && !named.isEmpty && e.dates.isEmpty {
                    pair(Selection(named, a.dates), Selection(named, b.dates))
                } else if named.isEmpty, let period = e.dates.first {
                    pair(Selection(a.names, period), Selection(b.names, period))
                }
            } else if let old, let new = e.dates.first, old.dates != .all {
                pair(old, Selection(names, new))
            }
            if named.count == 2 && e.dates.count <= 1 {
                pair(Selection([named[0]], date), Selection([named[1]], date))
            }
        }

        let removing = s.any("remove", "drop", "exclude", "excluding", "minus", "without", "except", "omit", "subtract") ||
            s.contains("take out", "leave off", "leave out")
        let substituting = (s.any("replace", "swap", "switch", "change", "instead", "not") ||
                            s.contains("in place of")) && named.count > 1
        let narrowing = !named.isEmpty && !removing && !substituting &&
            s.any("only", "alone", "just", "solely") && prior?.other == nil
        let allowEdit = removing || substituting
        let explicitlyOrdered = e.dates.count == 2 && !suggested.isEmpty &&
            s.contains("@date first", "@date as the baseline")
        let required = Set(named)
        let replacement: Window? = {
            guard e.dates.count == 2 else { return nil }
            if s.contains("instead of @date", "not @date") && !s.contains("not @date @date") { return e.dates[0] }
            if s.any("replace", "change", "switch", "swap", "not") { return e.dates[1] }
            return nil
        }()
        let fixedPair = suggested.first(where: { $0.op == .compare })
        let bothDates = prior?.other != nil && hinted == nil && e.dates.count == 1 && s.any("both")
        let explicitSide = prior?.other != nil && fixedPair != nil &&
            (s.contains("leave @item alone", "keep @item unchanged", "keep @item the same") ||
             (substituting && s.any("swap", "replace", "switch") && named.count == 2 && !s.any("reverse", "flip")))
        let canExecute = !named.isEmpty || prior != nil || hinted != nil || q4 != .clarify
        func allowed(_ f: Frame) -> Bool {
            if f == .clarify { return true }
            guard canExecute, f.primary != f.other else { return false }
            let items = Set(f.primary.names + (f.other?.names ?? []))
            if !required.isEmpty && (items.isEmpty || (!allowEdit && !required.isSubset(of: items))) { return false }
            if narrowing && required != items { return false }
            if let unknown, Set(unknown) != items { return false }
            if allowEdit && !required.subtracting(previousNames + (prior?.other?.names ?? [])).isSubset(of: items) {
                return false
            }
            if !all && !previousNames.isEmpty && items.isEmpty { return false }
            let requiredDates = replacement.map { [$0] } ?? e.dates
            if !requiredDates.allSatisfy({ f.primary.dates == $0 || f.other?.dates == $0 }) { return false }
            if e.dates.isEmpty && previousDate != .all && f.primary.dates == .all && f.other == nil { return false }
            if (explicitlyOrdered || explicitSide || bothDates) && f != fixedPair { return false }
            if s.contains("in place of @item"), let removed = named.last, items.contains(removed) { return false }
            if let hinted, !s.any("compare", "versus", "vs", "difference", "against"), f.op != hinted,
               (s.contains("how many", "have i paid", "the most", "the least") && e.dates.count < 2 && named.count <= 1 ||
                scope.open != nil && s.withdrawal && s.any("total", "count", "average", "list")) {
                return false
            }
            if let open = space.resumption {
                if !all && named.isEmpty && !open.names.isEmpty && Set(open.names) != items { return false }
                if e.dates.isEmpty && !open.dates.allSatisfy({ f.primary.dates == $0 || f.other?.dates == $0 }) { return false }
            }
            return true
        }
        let sorted = rank.frames.indices.sorted {
            rank.scores[$0] == rank.scores[$1] ? $0 < $1 : rank.scores[$0] > rank.scores[$1]
        }
        // A precise, supported request to list a previous selection is
        // stronger evidence than a low-confidence refusal by the advisor.
        let explicitList = hinted == .list && prior != nil && scope.open == nil && named.isEmpty &&
            e.dates.isEmpty && e.constraints.isEmpty && s.any("list", "show", "receipts", "see") &&
            s.any("it", "that", "those", "them", "these")
        var candidates = [q4] + suggested + [.clarify]
        if explicitList, let old { candidates = [Frame(.list, old), .clarify] }
        if let native = e.reference, !e.unseenReference { candidates.append(native) }
        candidates += sorted.prefix(3).map { rank.frames[$0] }
        var seen = Set<Frame>()
        var context = [String]()
        if scope.open != nil { context.append("pending") }
        if space.fresh { context.append("fresh") }
        if allowEdit { context.append("edit") }
        if named.isEmpty { context.append("implicit") }
        if prior?.other != nil { context.append("paired") }
        if unknown != nil { context.append("absent") }
        if e.dates.isEmpty { context.append("inheritDate") }
        if hinted == nil { context.append("noCue") }
        if s.withdrawal { context.append("withdraw") }
        if rank.margin > 2 { context.append("strong") }
        if q4 == .clarify { context.append("declined") }
        if scope.open?.requirements.contains(.period) == true { context.append("supplyPeriod") }
        if s.any("include", "add", "also", "alongside") { context.append("include") }
        if s.any("remove", "drop", "minus", "exclude") { context.append("remove") }
        if s.any("swap", "replace", "switch") { context.append("replace") }
        if s.any("instead", "actually", "meant", "correction") { context.append("revise") }
        if s.any("both", "together", "combined") { context.append("both") }
        for f in candidates where allowed(f) && seen.insert(f).inserted {
            var roles = [f == .clarify ? "decline" : "execute"]
            if f == q4 { roles.append("q4") }
            if f == rank.best { roles.append("raw") }
            if f == suggested.first { roles.append("editPlan") }
            if f == candidates.first { roles.append("default") }
            if f == e.reference { roles.append("parser") }
            if f.op == hinted { roles.append("cue") }
            if f.op == inherited { roles.append("repeat") }
            if f.primary == sameGroup { roles.append("scope") }
            if f.primary == old { roles.append("previous") }
            if f.other != nil { roles.append("pair") }
            var x = roles + ["op." + f.op.rawValue]
            if scope.open != nil { x.append("role.pending") }
            if prior?.other != nil { x.append("role.paired") }
            for role in roles {
                for tag in context { x.append(role + "." + tag) }
            }
            frames.append(f)
            features.append(x.sorted())
        }
    }
}

struct CorrectionQuery {
    struct Weights: Decodable {
        let format: Int
        let weights: [String: Double]
        let prior: Double
        var experts: Bool?
    }
    let base: RecoveryQuery
    let model: Weights
    init(_ path: String) throws {
        base = try RecoveryQuery("\(root)/Q4/weights.json")
        if path == "guard" || path == "control" {
            model = Weights(format: 5, weights: [:], prior: 0)
        } else {
            model = try JSONDecoder().decode(Weights.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            guard model.format == 5, !model.weights.isEmpty, model.prior.isFinite, model.weights.values.allSatisfy(\.isFinite)
                else { throw LabError.invalid("Invalid correction weights") }
        }
    }

    func choose(_ choices: CorrectionChoices) -> Frame {
        var best = 0, score = -Double.infinity
        var prefix = ""
        if model.experts == true {
            if choices.features.contains(where: { $0.contains("role.pending") }) { prefix = "pending/" }
            else if choices.features.contains(where: { $0.contains("role.paired") }) { prefix = "paired/" }
            else { prefix = "plain/" }
        }
        for (i, features) in choices.features.enumerated() {
            let value = features.reduce(i == 0 ? model.prior : 0.0) { $0 + (model.weights[prefix + $1] ?? 0.0) }
            if value > score { score = value; best = i }
        }
        return choices.frames[best]
    }

    static func prepare(_ input: ChatInput, memory: inout QuestionMemory, lexicon: Lexicon) -> RepairSpace {
        let words = Lexicon.tokens(input.text)
        // An explicit new question resets context even if it contains
        // words which would also withdraw an earlier restriction.
        let fresh = ["new question", "separate question", "separate request", "start fresh", "start over",
                     "new topic", "moving on", "different question"].contains {
            words.starts(with: $0.split(separator: " ").map(String.init))
        }
        if fresh { memory = QuestionMemory() }
        return RepairSpace(input, memory: memory, lexicon: lexicon)
    }

    func turn(_ input: ChatInput, memory: inout QuestionMemory, lexicon: Lexicon) -> Frame {
        let space = Self.prepare(input, memory: &memory, lexicon: lexicon)
        let choices = CorrectionChoices(space: space, base: base)
        let frame = choose(choices)
        memory.recordCorrection(frame, from: space, unresolved: choices.scope.unresolved)
        return frame
    }
}
