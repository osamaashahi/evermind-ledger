import Foundation
@testable import QueryLedger

/// The prior for a repair is provisional. Executable candidates still have
/// to come from grounded ledger names, explicit periods and supported ops.
struct RepairSpace {
    let input: ChatInput
    let base: JointSpace
    let signals: QuerySignal
    let resumption: Unresolved?
    let blocked: Bool
    let fresh: Bool
    let abandoned: Bool
    let programs: [Program]
    let attributes: [String]
    var command: Bool { input.text.hasPrefix("/") }

    init(_ input: ChatInput, memory: QuestionMemory, lexicon: Lexicon) {
        self.input = input
        let (answered, open) = memory.context(for: input)
        let revised = Self.normalized(input, lexicon)
        let raw = JointSpace(revised, history: answered, lexicon: lexicon)
        let s = QuerySignal(raw.evidence)
        signals = s
        let withdrawing = open?.requirements.contains { $0 != .uncertain && $0 != .period && s.resolves($0) } ?? false
        let reset = (s.reset || s.any("forget", "cancel") && s.any("question", "request")) && !withdrawing
        abandoned = reset && s.metric == nil && s.e.mentions.isEmpty
        let standalone = s.metric != nil && !s.any("same", "then", "instead", "them", "those", "that", "it",
                                                   "meant", "mean", "correction", "both", "these")
            && (!s.e.mentions.isEmpty || s.contains("all items", "everything", "across all"))
        let changedItem = !s.e.mentions.isEmpty && !(open?.names.isEmpty ?? true)
            && Set(s.e.mentions).isDisjoint(with: open?.names ?? [])
        let independent = open != nil && !withdrawing && standalone &&
            (changedItem || !s.e.dates.isEmpty || s.any("everything"))
        fresh = reset || independent || input.text.hasPrefix("/")
        let resume = fresh ? nil : open
        resumption = resume
        blocked = resume?.requirements.contains { !s.resolves($0) } ?? false
        var context = fresh ? History() : answered
        if let pending = resume, let provisional = pending.anchor {
            context.append(provisional, mentions: pending.names)
        }
        let space = (fresh || resume != nil) ? JointSpace(revised, history: context, lexicon: lexicon) : raw
        base = space
        let e = space.evidence
        programs = Self.expanded(space, pending: resume)
        var x = Set(space.attributes)
        if let metric = s.metric { x.insert("signal." + metric.rawValue) }
        if s.vague { x.insert("vagueWindow") }
        if fresh { x.insert("restart") }
        if let pending = resume {
            x.insert("unanswered")
            x.insert("unansweredOp." + (pending.metric?.rawValue ?? "none"))
            for attr in pending.requirements { x.insert("need." + attr.rawValue) }
            x.insert(blocked ? "stillMissing" : "supplied")
            if !pending.names.isEmpty { x.insert("pendingLabels") }
            if !pending.dates.isEmpty { x.insert("pendingRange") }
            if !pending.names.isEmpty && e.mentions.isEmpty { x.insert("carryLabels") }
            if !pending.dates.isEmpty && e.dates.isEmpty { x.insert("carryPeriod") }
        }
        if e.mentions.count > 1 {
            let slots = e.tokens.filter { ["@item", "versus", "with", "to", "and", "instead", "for", "of", "vs"].contains($0) }
            x.insert("ordered." + slots.joined(separator: "."))
        }
        if s.any("drop", "leave", "minus", "exclude", "except", "remove", "omit", "skip", "off", "take", "subtract") {
            x.insert("removal")
        }
        if s.any("switch", "replace", "swap", "change", "instead", "substitute") { x.insert("substitution") }
        if s.any("only", "alone", "solely", "just") { x.insert("restrict") }
        if s.any("either", "or", "any") { x.insert("alternative") }
        if s.any("forget", "ignore", "never", "actually", "no", "meant", "sorry") { x.insert("revision") }
        attributes = x.sorted()
    }

    func factors(for p: Program) -> [String] {
        var factors = base.factors(for: p)
        let f = p.frame
        if f == .clarify { return factors }
        if f.op == signals.metric { factors.append("metricCue") }
        if let pending = resumption {
            if pending.metric == f.op { factors.append("pendingMetric") }
            let identities = Set(f.primary.names + (f.other?.names ?? []))
            if !pending.names.isEmpty && Set(pending.names) == identities { factors.append("pendingItems") }
            if !pending.dates.isEmpty && pending.dates.first == f.primary.dates { factors.append("pendingTime") }
            if f.op == pending.metric && !blocked { factors.append("filledMetric") }
        }
        if let other = f.other, let old = base.evidence.history.last, let oldOther = old.other {
            if old.primary == f.primary { factors.append("keepLeft") }
            if oldOther == other { factors.append("keepRight") }
            if old.primary.names == f.primary.names && oldOther.names == other.names { factors.append("sameOperands") }
        }
        return factors
    }

    private static func normalized(_ input: ChatInput, _ lexicon: Lexicon) -> ChatInput {
        // Longest ledger labels take priority over calendar aliases.
        let words = Lexicon.tokens(input.text)
        guard !input.text.hasPrefix("/"), input.text.utf8.count <= 600, words.count <= 64 else { return input }
        var result = [String]()
        var i = 0
        while i < words.count {
            if let (_, count) = lexicon.longest(in: words, at: i) {
                result += words[i..<(i + count)]
                i += count
                continue
            }
            let tail = words[i...]
            if tail.starts(with: ["including", "today"]) && ["days", "week"].contains(result.last ?? "") {
                i += 2
            } else if tail.starts(with: ["any", "date"]) || tail.starts(with: ["any", "period"]) ||
                tail.starts(with: ["all", "history"]) {
                result += ["all", "time"]
                i += 2
            } else if ["last", "this", "current", "previous"].contains(words[i]),
                      tail.count >= 3, ["full", "whole", "complete"].contains(words[i+1]),
                      ["week", "month", "year"].contains(words[i+2]) {
                result += [words[i], words[i+2]]
                i += 3
            } else if ["week", "month", "year"].contains(words[i]), tail.dropFirst().starts(with: ["to", "date"]) {
                if result.last != "this" { result.append("this") }
                result.append(words[i])
                i += 3
            } else {
                result.append(words[i])
                i += 1
            }
        }
        if ["thanks", "please"].contains(result.last ?? "") { result.removeLast() }
        if ["alright", "okay", "ok", "hey"].contains(result.first ?? "") && result.count > 1 { result.removeFirst() }
        guard result != words else { return input }
        return ChatInput(text: result.joined(separator: " "), day: input.day, format: input.format,
                         currency: input.currency, chatID: input.chatID)
    }

    private static func expanded(_ space: JointSpace, pending: Unresolved?) -> [Program] {
        var choices = space.programs
        var seen = Set(choices.map(\.frame))
        let e = space.evidence
        let s = QuerySignal(e)
        let last = e.history.last
        guard e.mentions.count <= 12 && e.dates.count <= 2 else { return choices }
        let date = e.dates.first ?? last?.primary.dates ?? pending?.dates.first ?? .all
        func add(_ f: Frame, _ role: String) {
            guard f.primary != f.other, seen.insert(f).inserted else { return }
            choices.append(Program(f, items: role, date: e.dates.isEmpty ? "inherit" : "stated",
                                   relation: f.op == .compare ? role : "-", repeats: f.op == last?.op))
        }
        func singles(_ names: [String], _ role: String) {
            guard !names.isEmpty else { return }
            let sel = Selection(names, date)
            for op: Operation in [.total, .list, .exists, .count, .first, .latest, .largest, .smallest, .average] {
                add(Frame(op, sel), role)
            }
        }
        if let pending {
            let names = e.mentions.isEmpty ? pending.names : e.mentions
            singles(names, "restored")
            if let prior = pending.dates.first, !pending.names.isEmpty && !e.mentions.isEmpty {
                add(Frame(.compare, Selection(pending.names, prior), Selection(e.mentions, date)), "completedPair")
            }
            if names.count == 2 {
                add(Frame(.compare, Selection([names[0]], date), Selection([names[1]], date)), "restored")
            }
            if let prior = pending.dates.first, let next = e.dates.first {
                add(Frame(.compare, Selection(names, prior), Selection(names, next)), "time")
                add(Frame(.compare, Selection(names, next), Selection(names, prior)), "reverse")
            }
        }
        if space.global && !e.mentions.isEmpty {
            for op: Operation in [.total, .list, .count, .average, .first, .latest, .smallest, .largest, .exists] {
                add(Frame(op, Selection([], date)), "all")
            }
        }
        if let a = last?.primary, !e.mentions.isEmpty {
            let old = Set(a.names)
            let named = Set(e.mentions)
            let removed = old.subtracting(named)
            let new = named.subtracting(old)
            if !new.isEmpty && e.mentions.count > 1 {
                singles(Array(new), "newOnly")
                singles(Array(removed.union(new)), "replace")
            }
            if e.mentions.count > 1 && s.any("keep", "drop", "remove", "forget", "instead", "replace", "change", "only", "just", "off") {
                for k in 1..<e.mentions.count {
                    singles(Array(e.mentions[..<k]), "firstPart")
                    singles(Array(e.mentions[k...]), "lastPart")
                }
            }
            if let b = last?.other {
                let additions = named.subtracting(old.union(b.names))
                for (side, other, left) in [(a, b, true), (b, a, false)] {
                    let retained = Set(side.names).subtracting(named)
                    let changed = retained.union(additions)
                    if !changed.isEmpty {
                        let target = Selection(Array(changed), e.dates.first ?? side.dates)
                        add(left ? Frame(.compare, target, other) : Frame(.compare, other, target),
                            left ? "replaceLeft" : "replaceRight")
                    }
                }
            }
        }
        return choices
    }
}
