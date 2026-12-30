import Foundation

/// A question describes a calculation, never a price or a write. Resolve each
/// explicit constraint before borrowing a missing one from the previous turn.
enum SpendingLanguage {
    fileprivate typealias Metric = SpendingQuery.Metric
    fileprivate typealias Selection = SpendingQuery.Selection
    fileprivate typealias Period = QuestionDates.Range

    private static let openers: Set<String> = [
        "who", "how", "what", "when", "which", "where", "why", "what's", "whats", "when's",
        "did", "have", "has", "is", "was", "were", "are", "do", "can", "could", "would",
        "show", "list", "give", "tell", "compare", "find", "count", "pull", "take",
        "total", "sum", "average", "avg", "number", "spending", "payments", "expenses",
        "latest", "first", "last", "earliest", "recent", "largest", "biggest", "highest",
        "cheapest", "smallest", "lowest", "yesterday", "today", "this", "any",
        "please", "check", "display", "calculate", "add", "same", "and", "vs", "versus"
    ]

    static func isQuestion(_ text: String, following: Bool) -> Bool {
        let key = ItemName.key(text).replacingOccurrences(of: "’", with: "'")
        guard let head = key.split(separator: " ").first else { return false }
        if key.hasPrefix("/") || openers.contains(String(head)) || QuestionDates.namedDayOrMonth(String(head)) {
            return true
        }
        // A question mark as a price is part of the purchase grammar.
        if key.hasSuffix("?") && !key.hasSuffix(" ?") { return true }
        if key.contains(" vs ") || key.contains(" versus ") { return true }
        guard following, !key.contains("?") else { return false }
        if key.contains(where: \.isNumber) {
            return key.split(separator: " ").contains { ["day", "days", "weeks", "months", "years"].contains($0)
                || QuestionDates.namedDayOrMonth(String($0)) || ($0.count == 10 && $0.contains("-")) }
        }
        return ["only", "just", "for", "include", "exclude", "drop", "leave", "instead",
                "actually", "make", "now", "restrict", "or", "also", "then", "at", "previous",
                "past", "during", "over", "in", "from", "on"].contains(head)
            || key.hasPrefix("i mean ") || key.hasPrefix("that ") || key.hasPrefix("the ")
    }

    static func allowsLabel(_ key: String) -> Bool {
        guard let head = key.split(separator: " ").first else { return false }
        return ["take", "first", "give", "pull"].contains(head)
    }

    static func resolve(_ text: String, day: String, previous: SpendingQuery?, known: Set<String>) -> SpendingQuery? {
        guard text.utf8.count <= 600 else { return nil }
        let words = tokens(text)
        guard !words.isEmpty, words.count <= 60 else { return nil }
        let context = previous.flatMap { $0.metric == .compare || $0.metric == .clarify ? nil : $0 }
        let keys = words.map { $0.lowercased() }
        if let split = comparisonBoundary(keys) {
            return comparison(Array(words[..<split]), Array(words[(split + 1)...]), day: day, previous: context, known: known)
        }
        guard !keys.contains("compare"), !keys.contains("than"),
              let part = Clause(words, day: day, previous: context, known: known),
              let query = part.question(previous: context) else { return nil }
        return try? query.validated()
    }

    private static func tokens(_ text: String) -> [String] {
        var result = [String]()
        let body = text.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: ",", with: " , ")
        for word in body.split(whereSeparator: \.isWhitespace) {
            switch word.lowercased() {
            case "what's", "whats": result += ["what", "is"]
            case "when's": result += ["when", "is"]
            case "i've", "ive": result += ["i", "have"]
            case "vs.": result.append("vs")
            case "today's", "yesterday's", "week's", "month's", "year's":
                result.append(String(word.dropLast(2)))
            default: result.append(String(word))
            }
        }
        return result
    }

    private static func comparisonBoundary(_ keys: [String]) -> Int? {
        if let boundary = keys.firstIndex(where: { ["vs", "versus", "than"].contains($0) }) { return boundary }
        if keys.contains("compare") || keys.contains("compared") || keys.contains("difference") {
            return keys.firstIndex(where: { ["to", "with"].contains($0) }) ?? keys.firstIndex(of: "and")
        }
        if keys.contains("more") || keys.contains("less") { return keys.firstIndex(of: "or") }
        return nil
    }

    /// Each side may share an explicit period or item with its sibling.
    /// "That" is different: preserve the entire referenced scope on that side.
    private static func comparison(_ left: [String], _ right: [String], day: String,
                                   previous: SpendingQuery?, known: Set<String>) -> SpendingQuery? {
        guard !right.isEmpty,
              let a = Clause(left.isEmpty ? ["that"] : left, day: day, previous: previous, known: known, comparing: true),
              let b = Clause(right, day: day, previous: previous, known: known, comparing: true),
              a.hasScope || a.reference, b.hasScope || b.reference,
              (!a.reference && !b.reference) || previous != nil else { return nil }
        func side(_ part: Clause, sharing other: Clause) -> SpendingQuery.Scope {
            let prior = part.reference || other.reference ? previous : nil
            let items = part.items ?? (part.reference ? nil : other.items) ?? prior?.items ?? .all
            let period = part.period ?? (part.reference || part.allTime ? nil : other.period)
            return .init(items: items, from: period?.from ?? (part.allTime ? nil : prior?.from),
                         until: period?.until ?? (part.allTime ? nil : prior?.until))
        }
        let first = side(a, sharing: b)
        let second = side(b, sharing: a)
        guard first != second else { return nil }
        return try? SpendingQuery(items: first.items, from: first.from, until: first.until,
                                  metric: .compare, against: second).validated()
    }

    private struct Clause {
        let items: Selection?
        let period: Period?
        let allTime: Bool
        let reference: Bool
        let keys: [String]
        let metric: Metric?
        let contextual: Bool
        var hasScope: Bool { items != nil || period != nil || allTime }

        init?(_ words: [String], day: String, previous: SpendingQuery?, known: Set<String>, comparing: Bool = false) {
            var body = words
            guard let date = extractPeriod(&body, day: day, previous: previous) else { return nil }
            period = date.range
            allTime = date.allTime
            keys = labelAwareKeys(body, known: known)
            let set = Set(keys)
            let phrase = " " + keys.joined(separator: " ") + " "
            reference = !set.isDisjoint(with: ["it", "that", "those", "these", "them", "same", "ones", "both"])
            guard !reference || previous != nil || phrase.contains(" make that ") else { return nil }
            let starts = keys.first ?? ""
            let linked = ["and", "or", "also", "then", "too", "instead", "just", "only", "now",
                          "for", "on", "in", "over", "actually", "restrict", "include", "exclude",
                          "leave", "drop", "add", "make", "i"].contains(starts)
                || phrase.contains(" about ") || set.contains("instead") || set.contains("only")
            guard let action = operation(keys, comparing: comparing) else { return nil }
            metric = action.value
            guard let selection = selection(body, keys: keys, previous: previous, comparing: comparing) else { return nil }
            items = selection.value
            let short = set.isDisjoint(with: subjects) && set.isDisjoint(with: ["did", "have", "my", "i", "all"])
            contextual = reference || linked || metric == nil || set.contains("just")
                || (short && (items == nil || set.contains("were") || set.contains("was")))
        }

        func question(previous: SpendingQuery?) -> SpendingQuery? {
            let prior = contextual ? previous : nil
            guard hasScope || metric != nil || reference else { return nil }
            if prior == nil && !hasScope && Set(keys).isDisjoint(with: subjects)
                && !keys.contains("total") { return nil }
            if prior == nil && metric == nil && !keys.isEmpty && items == nil { return nil }
            if prior == nil, keys.contains("about") || keys.first == "and" || keys.first == "or"
                || keys.contains("instead") || keys.contains("one") { return nil }
            if metric == nil && prior == nil && period == nil && !allTime { return nil }
            let base = allTime ? nil : prior
            return SpendingQuery(items: items ?? prior?.items ?? .all, from: period?.from ?? base?.from,
                                 until: period?.until ?? base?.until, metric: metric ?? prior?.metric ?? .total)
        }
    }
}

private extension SpendingLanguage {
    struct DateConstraint {
        var range: Period?
        var allTime = false
    }

    /// Longest complete calendar expression wins. A second range in one
    /// clause is ambiguous. Leave all unconsumed words for validation.
    static func extractPeriod(_ words: inout [String], day: String, previous: SpendingQuery?) -> DateConstraint? {
        var result = DateConstraint()
        var index = 0
        while index < words.count {
            let rest = words[index...].prefix(12).map { $0.lowercased() }
            let head = rest[0]
            var count = 0
            var range: Period?
            let unit = ["day", "week", "month", "year"].contains(head)
            if rest.starts(with: ["all", "time"]) || rest.starts(with: ["all", "dates"]) ||
                head == "ever" || head == "overall" {
                count = head == "all" ? 2 : 1
            } else if unit && rest.starts(with: [head, "before", "that"]) {
                guard let start = previous?.from, let anchor = PurchaseDay.offset(start, by: -1) else { return nil }
                range = QuestionDates.parse("this " + head, day: anchor)
                if head == "day" { range = .init(from: anchor, until: start) }
                guard range?.until == start else { return nil }
                count = 3
            } else if unit && index > 0 && words[index - 1].lowercased() == "same" {
                guard previous != nil else { return nil }
                words.remove(at: index)
                continue
            } else if unit && index >= 2 && words[(index - 2)..<index].map({ $0.lowercased() }) == ["of", "the"] {
                range = QuestionDates.parse("this " + head, day: day)
                guard range != nil else { return nil }
                count = 1
            } else if QuestionDates.canStart(head) {
                for length in (1...rest.count).reversed() {
                    let phrase = rest.prefix(length).joined(separator: " ").replacingOccurrences(of: " ,", with: ",")
                    if let parsed = QuestionDates.parse(phrase, day: day) {
                        // A bare year must be a date, not a proposed amount.
                        if length == 1, head.first?.isNumber == true, head.count == 4,
                           index > 0, ["pay", "paid", "spend", "spent", "cost"].contains(words[index - 1].lowercased()) {
                            return nil
                        }
                        range = parsed
                        count = length
                        break
                    }
                }
            }
            if count == 0 {
                if QuestionDates.namedDayOrMonth(head) { return nil }
                index += 1
                continue
            }
            guard result.range == nil && !result.allTime else { return nil }
            result = DateConstraint(range: range, allTime: range == nil)
            var lower = index
            if lower > 0 && words[lower - 1].lowercased() == "the" { lower -= 1 }
            if lower > 0 && ["over", "during", "throughout", "across", "from", "in", "on", "for"].contains(words[lower - 1].lowercased()) {
                if lower >= 2, ["pay", "spend", "spent"].contains(words[lower - 2].lowercased()),
                   ["for"].contains(words[lower - 1].lowercased()) { return nil }
                lower -= 1
            }
            words.removeSubrange(lower..<(index + count))
            index = lower
        }
        return result
    }

    static let subjects: Set<String> = [
        "purchase", "purchases", "payment", "payments", "expense", "expenses", "entry", "entries",
        "transaction", "transactions", "receipt", "receipts", "record", "records", "item", "items",
        "buy", "bought", "paid", "pay", "spending", "spend", "spends", "spent", "purchased", "outgoings"
    ]

    /// Optional outer result distinguishes an unsupported combination of
    /// operations from a fragment that may inherit the previous operation.
    struct Action { let value: Metric? }
    static func operation(_ keys: [String], comparing: Bool) -> Action? {
        let set = Set(keys)
        let phrase = " " + keys.joined(separator: " ") + " "
        func has(_ words: Set<String>) -> Bool { !set.isDisjoint(with: words) }
        var operations = Set<Metric>()
        if has(["count", "many", "often", "number", "times", "frequently"]) { operations.insert(.count) }
        if has(["average", "avg", "mean"]) && !phrase.contains(" i mean ") { operations.insert(.average) }
        if has(["first", "earliest", "oldest", "initial"]) { operations.insert(.first) }
        if has(["last", "latest", "recent", "recently", "newest"]) { operations.insert(.latest) }
        if has(["smallest", "least", "cheapest", "lowest", "minimum", "min"]) { operations.insert(.smallest) }
        if has(["largest", "biggest", "highest", "priciest", "maximum", "max", "costliest"])
            || set.contains("most") && !has(["recent", "recently"]) { operations.insert(.largest) }
        guard operations.count <= 1 else { return nil }
        if comparing { return operations.isEmpty && !has(["list", "each", "every"]) ? Action(value: .compare) : nil }
        if let value = operations.first { return Action(value: value) }
        if set.contains("much") && !set.contains("how") { return nil }
        if keys.first == "when" { return Action(value: .latest) }
        if has(["total", "sum", "much", "altogether", "combined", "together", "spending", "cost",
                "come", "came", "went", "amount"]) && !has(["history", "list", "each", "every"]) {
            return Action(value: .total)
        }
        if keys.first == "did" || keys.first == "have" || keys.first == "any" ||
            phrase.contains(" is there ") || phrase.contains(" are there ") { return Action(value: .exists) }
        if has(["list", "show", "display", "pull", "see", "take", "history", "each", "every", "everything",
                "buy", "bought", "purchased", "purchases", "entries", "transactions", "payments", "expenses"]) {
            return Action(value: .list)
        }
        if has(["spent", "paid", "pay", "spend", "add", "what"]) && !set.contains("about") {
            return Action(value: .total)
        }
        return Action(value: nil)
    }

    struct Items { let value: Selection? }

    private static let grammar: Set<String> = [
        "i", "my", "me", "the", "a", "an", "what", "when", "which", "how", "please", "can", "could",
        "you", "would", "tell", "get", "give", "show", "see", "find", "calculate", "check", "display",
        "do", "did", "does", "have", "has", "is", "was", "were", "are", "been", "there", "any", "yet",
        "of", "on", "for", "to", "in", "through", "from", "out", "up", "per",
        "much", "money", "amount", "amounts", "total", "sum", "altogether", "combined", "together",
        "come", "came", "went", "made", "logged", "recorded", "cost", "costs", "all", "anything", "everything",
        "list", "history", "ledger", "each", "every", "individual", "take", "pull", "based", "work",
        "average", "mean", "avg", "number", "count", "often", "many", "frequently", "times", "time",
        "latest", "last", "recent", "recently", "newest", "oldest", "earliest", "first", "initial",
        "largest", "biggest", "highest", "most", "priciest", "costliest", "maximum", "max", "expensive",
        "smallest", "least", "lowest", "cheapest", "minimum", "min",
        "about", "just", "only", "instead", "actually", "now", "then", "also", "same", "those", "them",
        "that", "these", "it", "one", "ones", "thing", "things", "period", "both", "too",
        "include", "exclude", "leave", "drop", "add", "restrict", "make", "but"
    ]

    /// Keep a label intact when words like "first" or "work" are part of
    /// the noun phrase. Never discard the target and default to all expenses.
    static func labelAwareKeys(_ words: [String], known: Set<String>) -> [String] {
        var keys = words.map { $0.lowercased() }
        let boundaries: Set<String> = [
            "and", ",", "or", "on", "for", "about", "per", "in", "together", "combined", "altogether",
            "instead", "too", "please", "then", "yet", "ever", "time", "last", "did", "do", "have"
        ]
        for start in keys.indices {
            let marked = start > 0 && ["on", "for", "about", "and", ","].contains(keys[start - 1])
            guard marked || !known.isEmpty else { continue }
            var end = start
            while end < words.count && !boundaries.contains(keys[end])
                && !subjects.contains(keys[end]) && ConversationParser.isLabelWord(words[end][...])
                && !unsupported.contains(keys[end]) {
                end += 1
            }
            guard end > start else { continue }
            let label = keys[start..<end].joined(separator: " ")
            if known.contains(label) || marked && !keys[start..<end].contains(where: grammar.contains)
                || marked && keys[start..<end].contains(where: { ["take", "work", "out"].contains($0) })
                || marked && end - start > 1 && keys[start] == "first" && !grammar.contains(keys[start + 1]) {
                for index in start..<end { keys[index] = "" }
            }
        }
        return keys
    }

    static func selection(_ body: [String], keys: [String], previous: SpendingQuery?, comparing: Bool) -> Items? {
        let phrase = " " + keys.joined(separator: " ") + " "
        let set = Set(keys)
        let exclude = !set.isDisjoint(with: ["drop", "exclude"]) || phrase.contains(" leave out ")
        let include = set.contains("include") || (set.contains("add") && !set.contains("up"))
        guard !(include && exclude), keys.count <= 1 || !["and", "or", ",", "the"].contains(keys.last ?? ""),
              !set.contains("or") || keys.first == "or",
              !set.contains("by"), !set.contains("but") || set.contains("same"),
              !set.contains("with") || comparing, !set.contains("per") || set.contains("average"),
              !set.contains("expensive") || set.contains("most") || set.contains("least") else { return nil }
        if let end = keys.last, ["on", "for"].contains(end),
           !phrase.contains(" based on "), !phrase.contains(" paid for "), !phrase.contains(" money on ") { return nil }
        var names = [String]()
        var label = [String]()
        var separated = false
        func finish() {
            if label.isEmpty { return }
            names.append(label.joined(separator: " "))
            label = []
            separated = false
        }
        for (index, key) in keys.enumerated() {
            if key == "and" || key == "," || key == "or" {
                finish()
                separated = true
                continue
            }
            if grammar.contains(key) || subjects.contains(key)
                || comparing && ["compare", "compared", "difference", "between", "more", "less"].contains(key)
                || key == "at" && phrase.contains(" at all ") || key == "two" && phrase.contains(" same two ") {
                finish()
                continue
            }
            // Unknown scope qualifiers must not turn into an all-items answer.
            guard ConversationParser.isLabelWord(body[index][...]),
                  !unsupported.contains(key), names.isEmpty || separated,
                  !(index + 1 < keys.count && ["paid", "pay", "buy", "bought", "spent", "spend"].contains(keys[index + 1]))
            else { return nil }
            label.append(body[index])
        }
        finish()
        if names.isEmpty, !comparing, !set.contains("those"), !set.contains("that"),
           !set.contains("it"), !set.contains("everything"), !set.contains("anything"),
           !set.contains("average"), !set.contains("all"),
           [" spend on ", " spent on ", " pay for ", " paid for "].contains(where: phrase.contains),
           !phrase.contains(" thing i paid for ") { return nil }
        if include || exclude {
            guard !names.isEmpty, let original = previous?.namedItems else { return nil }
            if include { names = ItemName.unique(original + names) }
            if exclude {
                let removing = Set(names.map(ItemName.identity))
                guard removing.isSubset(of: Set(original.map(ItemName.identity))) else { return nil }
                names = original.filter { !removing.contains(ItemName.identity($0)) }
                guard !names.isEmpty else { return nil }
            }
        }
        return Items(value: names.isEmpty ? nil : .named(names))
    }

    private static let unsupported: Set<String> = [
        "tax", "fees", "payer", "merchant", "category", "categories", "shop", "store", "charged",
        "cash", "card", "afford", "left", "payday", "morning", "afternoon", "evening", "night",
        "spring", "summer", "autumn", "fall", "winter", "week", "weeks", "month", "months", "year", "years",
        "day", "days", "weekend", "since", "past", "other", "regular", "maybe", "cheaper", "anyone",
        "where", "why", "who", "whose", "than", "difference", "less", "between", "ago", "until",
        "except", "excluding", "including", "outside", "under", "above", "below", "within", "during",
        "around", "approx", "roughly", "median", "daily", "weekly", "monthly", "yearly"
    ]
}
