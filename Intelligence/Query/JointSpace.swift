import Foundation
@testable import QueryLedger

/// Generate all supported operations for each plausible selection, including
/// a clarification. Q3 doesn't depend on the Q1 top five or either Q2 score.
struct JointSpace {
    let evidence: Evidence
    let programs: [Program]
    let attributes: [String]
    let constraints: Set<String>
    let input: ChatInput
    let lexicon: Lexicon

    init(_ input: ChatInput, history: History, lexicon: Lexicon) {
        let native = parse(input, history: history, known: lexicon.known)
        let normalized = JointLanguage.normalized(input)
        let e = Evidence(joint: Evidence(input: normalized, lexicon: lexicon, history: history, reference: native))
        evidence = e
        self.input = input
        self.lexicon = lexicon
        programs = Self.expand(e)
        constraints = e.constraints
        var x = Set(e.attributes())
        for tag in constraints { x.insert("constraint." + tag) }
        if !constraints.isEmpty { x.insert("qualified") }
        if e.unseenReference { x.insert("unknownLabel") }
        if let native {
            if native != .clarify && !e.unseenReference { x.insert("anchored") }
        }
        let words = Set(e.tokens)
        if words.contains("and") && words.contains("or") { x.insert("multipleConnectors") }
        if !words.isDisjoint(with: ["former", "latter", "left", "right", "second", "side"]) {
            x.insert("ordinal")
        }
        let phrase = " " + e.tokens.joined(separator: " ") + " "
        for cue in ["how many", "more than", "less than", "next to", "how much", "too much",
                    "how often", "was there", "the most", "the least", "add up", "in total"] {
            if phrase.contains(" " + cue + " ") { x.insert("cue." + cue) }
        }
        if let p = history.last {
            if let b = p.other, !e.mentions.isEmpty {
                if Set(e.mentions) == Set(p.primary.names) { x.insert("namedLeft") }
                if Set(e.mentions) == Set(b.names) { x.insert("namedRight") }
            }
            if let other = p.other {
                x.insert(other.names == p.primary.names ? "dateContrast" : "itemContrast")
            }
            if Set(e.mentions).isSubset(of: p.primary.names) && !e.mentions.isEmpty {
                x.insert("mentionedSubset")
            }
            if p.primary.names.count > 1 { x.insert("group") }
            if history.earlier != nil { x.insert("twoBack") }
        }
        if let j = e.tokens.firstIndex(of: "@item") {
            if j > 0 { x.insert("beforeItem." + e.tokens[j - 1]) }
            if j + 1 < e.tokens.count { x.insert("afterItem." + e.tokens[j + 1]) }
        }
        if !words.isDisjoint(with: ["whole", "entire", "full"]) && !words.isDisjoint(with: ["history", "ledger"]) {
            x.insert("allDates")
        }
        attributes = x.sorted()
    }

    /// Shared factors let an item edit learned with one metric generalize
    /// to other metrics. Distinguish an exact parse from partial agreement.
    func factors(for p: Program) -> [String] {
        var result = p.factors
        let f = p.frame
        if f == .clarify { return result }
        result.append("execute")
        if let prior = evidence.reference, prior != .clarify {
            if f == prior { result.append("exactParse") }
            if prior.op == f.op { result.append("nativeOperation") }
            if prior.primary.names == f.primary.names && prior.other?.names == f.other?.names {
                result.append("nativeItems")
            }
            if prior.primary.dates == f.primary.dates && prior.other?.dates == f.other?.dates {
                result.append("nativeDates")
            }
        }
        let names = Set(f.primary.names + (f.other?.names ?? []))
        if !Set(evidence.mentions).isSubset(of: names) { result.append("omittedItem") }
        if !evidence.dates.allSatisfy({ $0 == f.primary.dates || $0 == f.other?.dates }) {
            result.append("omittedPeriod")
        }
        if let prior = evidence.history.last {
            if prior.primary == f.primary { result.append("sameSelection") }
            if !prior.primary.names.isEmpty && names.isEmpty { result.append("resetItems") }
            if prior.primary.dates != .all && f.primary.dates == .all { result.append("resetTime") }
        }
        return result
    }

    private static func expand(_ e: Evidence) -> [Program] {
        var choices = e.programs()
        guard e.mentions.count <= 12 && e.dates.count <= 2 else { return choices }
        var seen = Set(choices.map(\.frame))
        let last = e.history.last
        let mentioned = Set(e.mentions)
        let dates = e.dates
        let words = Set(e.tokens)
        let metrics: [Operation] = [.total, .list, .count, .average, .first, .latest, .largest, .smallest, .exists]

        func add(_ f: Frame, _ items: String, _ time: String, _ relation: String = "-") {
            guard f.primary != f.other, seen.insert(f).inserted else { return }
            choices.append(Program(f, items: items, date: time, relation: relation, repeats: f.op == last?.op))
        }

        func singles(_ names: [String], _ dates: Window, _ items: String, _ time: String) {
            let scope = Selection(names, dates)
            for metric in metrics { add(Frame(metric, scope), items, time) }
        }

        if let native = e.reference {
            add(native, "parsed", "parsed", native.other == nil ? "-" : "parsed")
        }
        // Explicit global vs filtered comparisons have no second name.
        let global = !words.isDisjoint(with: ["everything", "all", "overall", "entire"])
        let contrast = !words.isDisjoint(with: ["compare", "comparison", "against", "versus", "vs", "than", "with"])
        if global && contrast && !mentioned.isEmpty {
            let base = dates.first ?? last?.primary.dates ?? .all
            let filtered = Selection(e.mentions, base)
            let whole = Selection([], dates.last ?? base)
            add(Frame(.compare, filtered, whole), "allRight", "pair", "items")
            add(Frame(.compare, whole, filtered), "allLeft", "pair", "items")
        }
        guard let last else { return choices }
        let a = last.primary
        let time = dates.first ?? a.dates
        let temporal = dates.isEmpty ? "inherit" : "stated"
        let old = Set(a.names)
        if e.history.order.count == 2 && mentioned.isEmpty && last.other == nil && dates.count <= 1 {
            let first = Selection([e.history.order[0]], time)
            let second = Selection([e.history.order[1]], time)
            add(Frame(.compare, first, second), "split", temporal, "split")
        }

        if dates.count == 2 && !words.isDisjoint(with: ["instead", "change", "swap", "forget", "replace"]) {
            for new in dates where new != a.dates {
                singles(mentioned.isEmpty ? a.names : e.mentions, new, mentioned.isEmpty ? "inherit" : "stated", "replace")
                if let b = last.other, b.dates == a.dates {
                    add(Frame(.compare, Selection(a.names, new), Selection(b.names, new)), "pair", "replace", "revise")
                }
            }
        }
        if mentioned.count > 1 && !words.isDisjoint(with: ["instead", "replace", "change", "only", "just", "leave", "keep"]) {
            let operands = old.union(last.other?.names ?? [])
            let new = Array(mentioned.subtracting(operands))
            if !new.isEmpty {
                singles(new, time, "substitute", temporal)
                if let b = last.other {
                    add(Frame(.compare, Selection(new, a.dates), b), "replaceLeft", "pair", "revise")
                    add(Frame(.compare, a, Selection(new, b.dates)), "replaceRight", "pair", "revise")
                    if a.names == b.names {
                        add(Frame(.compare, Selection(new, a.dates), Selection(new, b.dates)), "stated", "pair", "revise")
                    }
                }
            }
        }
        if let b = last.other {
            if !mentioned.isEmpty && a.names == b.names {
                let combined = Array(old.union(mentioned))
                add(Frame(.compare, Selection(combined, a.dates), Selection(combined, b.dates)), "union", "pair", "revise")
            }
            if !dates.isEmpty && mentioned.isEmpty && dates.first == b.dates {
                add(Frame(.compare, b, a), "pair", "pair", "reverse")
            }
            if dates.isEmpty && mentioned.isEmpty {
                add(last, "pair", "pair", "repeat")
                // Preserve operand identity even when both items and dates
                // differ. Never combine the first item's dates with the other.
                singles(b.names, b.dates, "other", "other")
            }
            if !mentioned.isEmpty && dates.isEmpty {
                let names = Array(mentioned)
                add(Frame(.compare, Selection(names, a.dates), b), "replaceLeft", "pair", "revise")
                add(Frame(.compare, a, Selection(names, b.dates)), "replaceRight", "pair", "revise")
                if b.dates != a.dates {
                    singles(names, b.dates, "stated", "other")
                }
            }
            if dates.count == 1 {
                add(Frame(.compare, Selection(a.names, time), b), "pair", "replaceLeft", "revise")
                add(Frame(.compare, a, Selection(b.names, time)), "pair", "replaceRight", "revise")
                if a.dates == b.dates {
                    add(Frame(.compare, Selection(a.names, time), Selection(b.names, time)), "pair", "stated", "revise")
                }
            }
            if dates.count == 2 && mentioned.isEmpty {
                add(Frame(.compare, Selection(a.names, dates[0]), Selection(b.names, dates[1])), "pair", "pair", "revise")
            }
            if mentioned.isEmpty && !a.names.isEmpty && !b.names.isEmpty && a.dates == b.dates {
                singles(a.names + b.names, time, "combine", temporal)
            }
        } else if let earlier = e.history.earlier?.primary, mentioned.isEmpty,
                  !words.isDisjoint(with: ["both", "pair", "two", "combined", "together", "them", "those"]) {
            if earlier.dates == a.dates && !a.names.isEmpty && !earlier.names.isEmpty {
                singles(earlier.names + a.names, time, "combine", temporal)
            }
            add(Frame(.compare, earlier, a), "pair", "pair", "history")
        }

        if !mentioned.isEmpty && !old.isEmpty && dates.count <= 1 {
            let retained = old.subtracting(mentioned)
            if !retained.isEmpty && retained.count < old.count {
                singles(Array(retained), time, "subtract", temporal)
            }
            if !mentioned.isSubset(of: old) {
                singles(Array(old.union(mentioned)), time, "union", temporal)
                if !retained.isEmpty && retained != old {
                    let replaced = retained.union(mentioned.subtracting(old))
                    singles(Array(replaced), time, "replace", temporal)
                }
            }
        }
        return choices
    }
}
