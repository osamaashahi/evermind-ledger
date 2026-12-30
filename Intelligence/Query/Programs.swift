import Foundation
@testable import QueryLedger

/// Enumerate executable semantic frames rather than generating SQL, amounts,
/// or labels. Choices are expressed as edits relative to the last prediction.
struct Program {
    let frame: Frame
    let itemRole: String
    let dateRole: String
    let relation: String
    let repeats: Bool

    init(_ frame: Frame, items: String = "-", date: String = "-",
         relation: String = "-", repeats: Bool = false) {
        self.frame = frame
        self.itemRole = items
        self.dateRole = date
        self.relation = relation
        self.repeats = repeats
    }
}

extension Evidence {
    func programs() -> [Program] {
        let operations: [Operation] = [.total, .count, .list, .first, .latest, .largest, .smallest, .average, .exists]
        var output = [Program(.clarify)]
        guard mentions.count <= 12 && dates.count <= 2 else { return output }
        var seen = Set<Frame>()
        let last = history.last
        let previous = last?.primary
        let priorNames = previous?.names ?? []
        let explicit = Array(Set(mentions)).sorted()
        let args = Set(tokens)
        let subtract = !args.isDisjoint(with: ["drop", "exclude", "except", "leave", "excluding", "without",
                                                 "remove", "minus", "omit", "skip", "forget", "out", "off"])
        let add = !args.isDisjoint(with: ["add", "include", "including", "included", "also", "plus", "as", "with",
                                          "and", "too", "together", "combine", "both", "along", "throw", "count"])
        var labels: [([String], String)] = []
        var times: [(Window, String)] = []
        if !explicit.isEmpty {
            labels.append((explicit, "stated"))
            if !priorNames.isEmpty {
                let adding = Array(Set(priorNames + explicit)).sorted()
                if add && adding != explicit { labels.append((adding, "union")) }
                let remaining = priorNames.filter { !explicit.contains($0) }
                if subtract && !remaining.isEmpty && remaining.count < priorNames.count {
                    labels.append((remaining, "subtract"))
                }
            }
        } else {
            labels.append(([], "all"))
            if !priorNames.isEmpty { labels.append((priorNames, "inherit")) }
            if let b = last?.other {
                if b.names != priorNames {
                    labels.append((b.names, "other"))
                    labels.append((priorNames + b.names, "combine"))
                }
            } else if let a = history.earlier?.primary, a.dates == previous?.dates,
                      a.names.count == 1, priorNames.count == 1, a.names != priorNames,
                      !args.isDisjoint(with: ["both", "two", "together", "combined"]) {
                labels.append((a.names + priorNames, "combine"))
            }
        }
        if let range = dates.first {
            times.append((range, "stated"))
        } else {
            times.append((.all, "all"))
            if let p = previous, p.dates != .all { times.append((p.dates, "inherit")) }
            if let b = last?.other, b.dates != previous?.dates { times.append((b.dates, "other")) }
        }

        func append(_ frame: Frame, _ items: String, _ period: String, _ relation: String = "-") {
            if frame.primary == frame.other || !seen.insert(frame).inserted { return }
            output.append(Program(frame, items: items, date: period, relation: relation, repeats: frame.op == last?.op))
        }
        for (names, itemRole) in labels {
            for (range, dateRole) in times {
                let choice = Selection(names, range)
                if dates.count < 2 {
                    for op in operations { append(Frame(op, choice), itemRole, dateRole) }
                }
                if let p = previous, last?.other == nil {
                    append(Frame(.compare, p, choice), itemRole, dateRole, "prior")
                }
            }
        }

        // Split at any item boundary. Preserve verbal order. If only one
        // date or one item set is given, it is shared by the two operands.
        if dates.count == 2 {
            for (names, role) in labels {
                append(Frame(.compare, Selection(names, dates[0]), Selection(names, dates[1])), role, "pair", "time")
            }
        }
        if let slot = tokens.firstIndex(of: "@item"),
           let all = tokens.firstIndex(where: { $0 == "all" || $0 == "everything" }) {
            for (range, role) in times {
                let end = dates.count == 2 ? dates[1] : range
                if slot < all {
                    append(Frame(.compare, Selection(explicit, range), Selection([], end)), "leftOnly", role, "items")
                } else {
                    append(Frame(.compare, Selection([], range), Selection(explicit, end)), "rightOnly", role, "items")
                }
            }
        }
        if mentions.count >= 2 {
            for i in 1..<mentions.count {
                let a = Array(mentions[..<i]), b = Array(mentions[i...])
                for (range, role) in times {
                    let second = dates.count == 2 ? dates[1] : range
                    append(Frame(.compare, Selection(a, range), Selection(b, second)), "pair", role, "items")
                }
            }
        }
        if let a = previous, let b = last?.other {
            if dates.isEmpty && mentions.isEmpty {
                append(Frame(.compare, b, a), "pair", "pair", "reverse")
            }
            if a.names == b.names && !explicit.isEmpty {
                append(Frame(.compare, Selection(explicit, a.dates), Selection(explicit, b.dates)),
                       "stated", "pair", "revise")
            }
            let aggregate = !args.isDisjoint(with: ["combined", "combine", "together", "altogether", "sum"])
            if a.dates == b.dates, dates.count == 1, mentions.isEmpty, !aggregate, let range = dates.first {
                append(Frame(.compare, Selection(a.names, range), Selection(b.names, range)),
                       "pair", "stated", "revise")
            }
            // A replacement supplies both the old and new operands.
            if mentions.count >= 2 {
                let new = explicit.filter { !a.names.contains($0) && !b.names.contains($0) }
                if new.count == 1 {
                    if !a.names.isEmpty && Set(a.names + new) == Set(explicit) {
                        append(Frame(.compare, Selection(new, a.dates), b), "replaceLeft", "pair", "revise")
                    }
                    if !b.names.isEmpty && Set(b.names + new) == Set(explicit) {
                        append(Frame(.compare, a, Selection(new, b.dates)), "replaceRight", "pair", "revise")
                    }
                }
            }
            if dates.count == 2, let replacement = dates.first(where: { $0 != a.dates && $0 != b.dates }) {
                if dates.contains(a.dates) {
                    append(Frame(.compare, Selection(a.names, replacement), b), "pair", "replaceLeft", "revise")
                }
                if dates.contains(b.dates) {
                    append(Frame(.compare, a, Selection(b.names, replacement)), "pair", "replaceRight", "revise")
                }
            }
        }
        return output
    }

    /// Shared lexical features let the same phrase vote on operation,
    /// reference resolution, item edits, periods and comparison structure.
    func attributes() -> [String] {
        let words = Set(tokens)
        var result = Set(tokens.map { "w=" + $0 })
        let wrapped = ["^"] + tokens + ["$"]
        for (a, b) in zip(wrapped, wrapped.dropFirst()) { result.insert("b=" + a + "_" + b) }
        result.insert("bias")
        result.insert("items=\(min(mentions.count, 3))")
        result.insert("times=\(dates.count)")
        result.insert("length=\(min(tokens.count / 3, 4))")
        result.insert("structure=" + tokens.filter { $0.first == "@" }.joined())
        if let p = history.last {
            result.insert("previous")
            result.insert("after=" + p.op.rawValue)
            if !p.primary.names.isEmpty { result.insert("priorItems") }
            if p.primary.dates != .all { result.insert("priorPeriod") }
            if !Set(mentions).isDisjoint(with: p.primary.names) { result.insert("overlap") }
        }
        if unsafe { result.insert("unsupported") }
        if let pos = tokens.firstIndex(of: "@item"),
           let all = tokens.firstIndex(where: { $0 == "all" || $0 == "everything" }) {
            result.insert(pos < all ? "allAtEnd" : "allAtStart")
        }
        // Abstract vocabulary cues share strength across infrequent English
        // variants. No rule here selects a label or supplies an expected answer.
        let families = [
            ["smallest", "lowest", "cheapest", "least", "minimum", "min", "low"],
            ["highest", "largest", "biggest", "maximum", "max", "priciest", "costliest", "expensive", "high"],
            ["first", "earliest", "oldest", "initial"],
            ["latest", "last", "recent", "recently", "newest", "when"],
            ["average", "mean", "avg"], ["count", "many", "often", "number", "frequently"],
            ["total", "much", "sum", "altogether", "combined", "together"],
            ["compare", "comparison", "compared", "versus", "vs", "than", "difference", "against"],
            ["list", "show", "every", "each", "individual", "history", "rundown", "display"],
            ["it", "that", "them", "those", "these", "its", "ones", "same", "both"],
            ["also", "add", "plus", "include", "including", "included", "too"],
            ["drop", "exclude", "except", "leave", "excluding", "without", "remove"],
            ["instead", "only", "just", "about", "then", "and", "now"],
            ["expenses", "payments", "purchases", "entries", "transactions", "receipts", "records"],
            ["all", "any", "everything", "anything"], ["pay", "spend", "paid", "spent", "cost", "spending"],
            ["time", "times", "transactions", "purchases", "payments", "expenses", "entries"]
        ]
        for (i, group) in families.enumerated() where !words.isDisjoint(with: group) {
            result.insert("family=\(i)")
        }
        let phrase = " " + tokens.joined(separator: " ") + " "
        if phrase.contains(" next to ") || phrase.contains(" side by side ") || phrase.contains(" stack up ") {
            result.insert("family=7")
        }
        // Context-dependent contrasts are rare in full sentences. Distinguish
        // combining two operands from keeping them for another comparison.
        if history.last?.other != nil {
            if !words.isDisjoint(with: ["combined", "combine", "together", "altogether", "sum", "total"]) {
                result.insert("mergeOperands")
            }
            if words.isDisjoint(with: ["comparison", "difference", "compare", "versus", "vs", "against"]) {
                result.insert("implicitRelation")
            }
        }
        if let start = tokens.first, ["did", "have", "any", "has", "was", "is", "are", "do"].contains(start) {
            result.insert("polar")
        }
        return result.sorted()
    }
}
