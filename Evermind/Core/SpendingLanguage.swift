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
        "show", "list", "give", "tell", "remind", "get", "compare", "find", "count", "pull", "take", "bring", "look",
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
        if key.contains(" vs ") || key.contains(" versus ") || key.contains(" compared ") { return true }
        if !key.contains(where: \.isNumber), !key.contains("?"),
           [" today", " yesterday", " this week", " last week", " this month", " last month", " this year",
            " spending", " expenses", " total"].contains(where: key.hasSuffix) { return true }
        if ["i need ", "need ", "i want ", "my "].contains(where: key.hasPrefix),
           !Set(key.split(separator: " ").map(String.init)).isDisjoint(with: ["total", "average", "spending", "expenses", "payments"]) {
            return true
        }
        guard following, !key.contains("?") else { return false }
        if key.contains(where: \.isNumber) {
            return key.split(separator: " ").contains { ["day", "days", "weeks", "months", "years"].contains($0)
                || QuestionDates.namedDayOrMonth(String($0)) || ($0.count == 10 && $0.contains("-")) }
        }
        return ["only", "just", "for", "include", "exclude", "drop", "leave", "instead",
                "actually", "make", "now", "restrict", "filter", "limit", "narrow", "break", "or", "also", "then", "at", "previous",
                "past", "during", "over", "in", "from", "on"].contains(head)
            || key.hasPrefix("i mean ") || key.hasPrefix("that ") || key.hasPrefix("the ")
    }

    static func allowsLabel(_ key: String) -> Bool {
        guard let head = key.split(separator: " ").first else { return false }
        return ["take", "first", "give", "pull"].contains(head)
    }

    static func resolve(_ text: String, day: String, previous: SpendingQuery?,
                        earlier: SpendingQuery?, known: Set<String>, firstWeekday: Int = 2) -> SpendingQuery? {
        guard text.utf8.count <= 600 else { return nil }
        let raw = tokens(text)
        guard !raw.isEmpty, raw.count <= 60 else { return nil }
        let words = protectingNames(raw, known: known)
        let keys = words.map { $0.lowercased() }
        // Never answer a filtered or attributed question with unfiltered spending.
        if !Set(keys).isDisjoint(with: ["we", "he", "she", "his", "her", "their", "our", "whose", "who",
                                       "where", "why", "except", "without", "excluding", "not", "never"]) { return nil }
        var context = previous.flatMap { $0.metric == .compare || $0.metric == .clarify ? nil : $0 }
        // Only an explicit plural reference may combine two consecutive,
        // single-item scopes. Neither prices nor message contents are carried.
        if keys.contains("both"), keys.contains("them") || keys.contains("those"),
           let last = context, last.namedItems?.count != 2 {
            guard let before = earlier, before.metric == last.metric,
                  before.from == last.from, before.until == last.until,
                  let a = before.namedItems, let b = last.namedItems, a.count == 1, b.count == 1,
                  ItemName.unique(a + b).count == 2 else { return nil }
            context = SpendingQuery(items: .named(a + b), from: last.from, until: last.until, metric: last.metric)
        }
        if let split = comparisonBoundary(keys) {
            return comparison(Array(words[..<split]), Array(words[(split + 1)...]), day: day, previous: context, known: known, firstWeekday: firstWeekday)
        }
        if let previous, let other = previous.against {
            let pair = keys.contains("both") || keys.contains("two")
            let sharedPeriod = previous.from == other.from && previous.until == other.until
            if pair && sharedPeriod && !Set(keys).isDisjoint(with: ["together", "combined", "total"]),
               let a = previous.namedItems, let b = other.query.namedItems {
                context = SpendingQuery(items: .named(a + b), from: previous.from, until: previous.until)
            } else if keys.contains("comparison") || pair ||
                        ["and", "same", "just", "only"].contains(keys.first ?? "") {
                if let refined = refineComparison(words, day: day, known: known, previous: previous, other: other, firstWeekday: firstWeekday) {
                    return refined
                }
                // A fully specified new question is independent of the comparison.
                if pair || keys.contains("comparison") { return nil }
            }
        }
        guard !keys.contains("compare"), !keys.contains("than"), !keys.contains("comparison"),
              let part = Clause(words, day: day, previous: context, known: known, firstWeekday: firstWeekday),
              let query = part.question(previous: context) else { return nil }
        return try? query.validated()
    }

    /// Keep what was contrasted fixed. A period comparison can be narrowed
    /// to an item, and an item comparison moved to another period.
    private static func refineComparison(_ words: [String], day: String, known: Set<String>,
                                         previous: SpendingQuery, other: SpendingQuery.Scope, firstWeekday: Int) -> SpendingQuery? {
        let keys = words.map { $0.lowercased() }
        let repeating = keys.contains("two") && (keys.contains("compare") || keys.contains("more"))
        guard let part = Clause(words, day: day, previous: previous, known: known, firstWeekday: firstWeekday, comparing: repeating),
              part.metric == nil || repeating else { return nil }
        if previous.items == other.items, let items = part.items, part.period == nil, !part.allTime {
            return try? SpendingQuery(items: items, from: previous.from, until: previous.until, metric: .compare,
                                      against: .init(items: items, from: other.from, until: other.until)).validated()
        }
        if previous.from == other.from, previous.until == other.until, part.items == nil, part.hasScope {
            let period = part.period
            return try? SpendingQuery(items: previous.items, from: period?.from, until: period?.until, metric: .compare,
                                      against: .init(items: other.items, from: period?.from, until: period?.until)).validated()
        }
        return nil
    }

    private static func tokens(_ text: String) -> [String] {
        var result = [String]()
        let body = text.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
            .replacingOccurrences(of: ",", with: " , ")
        for word in body.split(whereSeparator: \.isWhitespace) {
            switch word.lowercased().replacingOccurrences(of: "’", with: "'") {
            case "what's", "whats": result += ["what", "is"]
            case "when's": result += ["when", "is"]
            case "i've", "ive": result += ["i", "have"]
            case "vs.": result.append("vs")
            case "all-time": result += ["all", "time"]
            case "compared": result.append("compare")
            case "today's", "yesterday's", "week's", "month's", "year's":
                result.append(String(word.dropLast(2)))
            default: result.append(String(word))
            }
        }
        return result
    }

    /// A mobile keyboard can substitute typographic apostrophes. An exact
    /// stored spelling takes priority when both names exist in the journal.
    static func storedName(_ name: String, known: Set<String>) -> String? {
        if known.contains(ItemName.key(name)) { return name }
        let alternative: String
        if name.contains("’") {
            alternative = name.replacingOccurrences(of: "’", with: "'")
        } else if name.contains("'") {
            alternative = name.replacingOccurrences(of: "'", with: "’")
        } else { return nil }
        return known.contains(ItemName.key(alternative)) ? alternative : nil
    }

    // Match only an entire stored name after a scope marker. Keep named
    // products such as "Vitamin B12", "Salt & Pepper" and "Sun cream"
    // together before extracting dates or removing question vocabulary.
    private static func protectingNames(_ words: [String], known: Set<String>) -> [String] {
        guard !known.isEmpty else { return words }
        var result = [String]()
        var index = 0
        let markers: Set<String> = ["on", "for", "about", "of", "and", ",", "compare", "vs", "versus", "with"]
        while index < words.count {
            var end = index + 1
            var token = words[index]
            if index > 0, markers.contains(words[index - 1].lowercased()) {
                for upper in (end...words.count).reversed() {
                    let part = words[index..<upper]
                    guard part.contains(where: { word in
                        word.contains(where: { !$0.isLetter }) ||
                            (word.lowercased() == "sun" && part.count > 1)
                    }) else { continue }
                    let name = part.joined(separator: " ")
                    guard name.contains(where: \.isLetter), let match = storedName(name, known: known) else { continue }
                    token = match
                    end = upper
                    break
                }
            }
            result.append(token)
            index = end
        }
        return result
    }

    private static func comparisonBoundary(_ keys: [String]) -> Int? {
        if let boundary = keys.firstIndex(where: { ["vs", "versus", "than", "against"].contains($0) }) { return boundary }
        if keys.contains("compare") || keys.contains("compared") || keys.contains("difference") {
            // "Month to date" is one calendar expression, never two sides.
            if let boundary = keys.firstIndex(of: "with") { return boundary }
            return keys.indices.first { keys[$0] == "to" && keys.dropFirst($0 + 1).first != "date" }
                ?? keys.firstIndex(of: "and")
        }
        if !Set(keys).isDisjoint(with: ["more", "less", "higher", "lower"]) {
            return keys.firstIndex(of: "or")
        }
        return nil
    }

    /// Each side may share an explicit period or item with its sibling.
    /// "That" is different: preserve the entire referenced scope on that side.
    private static func comparison(_ left: [String], _ right: [String], day: String,
                                   previous: SpendingQuery?, known: Set<String>, firstWeekday: Int) -> SpendingQuery? {
        guard !right.isEmpty,
              let a = Clause(left.isEmpty ? ["that"] : left, day: day, previous: previous, known: known, firstWeekday: firstWeekday, comparing: true),
              let b = Clause(right, day: day, previous: previous, known: known, firstWeekday: firstWeekday, comparing: true),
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
        if first.from == second.from && first.until == second.until {
            let one = first.query.namedItems.map { Set($0.map(ItemName.identity)) }
            let two = second.query.namedItems.map { Set($0.map(ItemName.identity)) }
            guard one != two else { return nil }
        }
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

        init?(_ words: [String], day: String, previous: SpendingQuery?, known: Set<String>, firstWeekday: Int, comparing: Bool = false) {
            var body = words
            guard let date = extractPeriod(&body, day: day, previous: previous, firstWeekday: firstWeekday) else { return nil }
            period = date.range
            allTime = date.allTime
            guard normalizePaymentTerms(&body, known: known) else { return nil }
            keys = labelAwareKeys(body, known: known)
            let set = Set(keys)
            let phrase = " " + keys.joined(separator: " ") + " "
            reference = !set.isDisjoint(with: ["it", "that", "those", "these", "them", "same", "ones", "both", "two"])
                || phrase.contains(" they add up ")
            guard !reference || previous != nil || phrase.contains(" make that ") else { return nil }
            let starts = keys.first ?? ""
            let linked = ["and", "or", "also", "then", "too", "instead", "just", "only", "now",
                          "for", "on", "in", "over", "actually", "restrict", "include", "exclude",
                          "leave", "drop", "add", "make", "i"].contains(starts)
                || phrase.contains(" about ") || set.contains("instead") || set.contains("only")
            guard let action = operation(keys, comparing: comparing) else { return nil }
            metric = action.value
            guard let selection = selection(body, keys: keys, previous: previous,
                                            metric: action.value, comparing: comparing, known: known) else { return nil }
            items = selection.value
            let short = set.isDisjoint(with: subjects) && set.isDisjoint(with: ["did", "have", "my", "i", "all"])
            let detail = items == nil && (!set.isDisjoint(with: ["each", "individual", "one", "then"])
                || phrase.contains(" in all ") || (set.isDisjoint(with: subjects) && date.range == nil && !date.allTime))
            // Ellipsis can leave the object of a verb unstated. Keep fully
            // specified questions independent, even in a long conversation.
            let omittedObject = items == nil && !set.contains("my") && !set.contains("all") && (
                (starts == "when" && !set.contains("i")) ||
                (metric == .average && set.contains("per") && period == nil) ||
                (metric == .exists && set.contains("any") && set.isDisjoint(with: ["expenses", "payments", "purchases", "money"])) ||
                (metric == .count && set.isDisjoint(with: subjects))
            )
            contextual = reference || linked || metric == nil || set.contains("just") || detail || omittedObject
                || (short && (items == nil || set.contains("were") || set.contains("was")))
        }

        func question(previous: SpendingQuery?) -> SpendingQuery? {
            let prior = contextual ? previous : nil
            guard hasScope || metric != nil || reference else { return nil }
            if prior == nil && !hasScope && Set(keys).isDisjoint(with: subjects)
                && !keys.contains("total") { return nil }
            if prior == nil && metric == nil && !keys.isEmpty && items == nil { return nil }
            if prior == nil, keys.contains("about") || keys.first == "and" || keys.first == "or"
                || keys.contains("instead") || (keys.contains("one") && !keys.contains("go")
                    && !keys.contains("transaction") && !keys.contains("payment")) { return nil }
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
    static func extractPeriod(_ words: inout [String], day: String, previous: SpendingQuery?, firstWeekday: Int) -> DateConstraint? {
        var result = DateConstraint()
        var index = 0
        while index < words.count {
            let rest = words[index...].prefix(12).map { $0.lowercased() }
            let head = rest[0]
            var count = 0
            var range: Period?
            let unit = ["day", "week", "month", "year"].contains(head)
            if rest.starts(with: ["those", "same", "days"]) {
                guard previous?.from != nil else { return nil }
                words.removeSubrange((index + 1)...(index + 2))
                index += 1
                continue
            }
            if head == "those", rest.count >= 3, rest[2] == "days" {
                guard let start = previous?.from, let end = previous?.until,
                      let last = PurchaseDay.offset(end, by: -1),
                      QuestionDates.parse("last " + rest[1] + " days", day: last, firstWeekday: firstWeekday)?.from == start
                else { return nil }
                // Keep the pronoun. The earlier bounds are already absolute.
                words.removeSubrange((index + 1)...(index + 2))
                index += 1
                continue
            }
            if rest.starts(with: ["since", "i", "started", "tracking"]) {
                count = 4
            } else if rest.starts(with: ["all", "time"]) || rest.starts(with: ["all", "dates"]) ||
                head == "ever" || head == "overall" {
                count = head == "all" ? 2 : 1
            } else if unit && rest.starts(with: [head, "before", "that"]) {
                guard let start = previous?.from, let anchor = PurchaseDay.offset(start, by: -1) else { return nil }
                range = QuestionDates.parse("this " + head, day: anchor, firstWeekday: firstWeekday)
                if head == "day" { range = .init(from: anchor, until: start) }
                guard range?.until == start else { return nil }
                count = 3
            } else if unit && index > 0 && ["same", "that"].contains(words[index - 1].lowercased()) {
                guard let start = previous?.from, let end = previous?.until else { return nil }
                if head == "day" && PurchaseDay.offset(start, by: 1) != end { return nil }
                words.remove(at: index)
                continue
            } else if unit && index >= 2 && words[(index - 2)..<index].map({ $0.lowercased() }) == ["of", "the"] {
                range = QuestionDates.parse("this " + head, day: day, firstWeekday: firstWeekday)
                guard range != nil else { return nil }
                count = 1
            } else if QuestionDates.canStart(head) {
                for length in (1...rest.count).reversed() {
                    let phrase = rest.prefix(length).joined(separator: " ").replacingOccurrences(of: " ,", with: ",")
                    if let parsed = QuestionDates.parse(phrase, day: day, firstWeekday: firstWeekday) {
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
            if let parsed = range, rest.prefix(count).last == "days",
               parsed.until == PurchaseDay.offset(day, by: 1) {
                var suffix = rest.dropFirst(count)
                if suffix.first == "," { suffix = suffix.dropFirst() }
                if suffix.starts(with: ["including", "today"]) || suffix.starts(with: ["counting", "today"]) {
                    count = rest.count - suffix.count + 2
                }
            }
            guard result.range == nil && !result.allTime else { return nil }
            result = DateConstraint(range: range, allTime: range == nil)
            var lower = index
            if lower > 0 && words[lower - 1].lowercased() == "the" { lower -= 1 }
            if lower > 0 && ["over", "during", "throughout", "across", "from", "in", "on", "for"].contains(words[lower - 1].lowercased()) {
                if lower >= 2, ["pay", "spend", "spent"].contains(words[lower - 2].lowercased()),
                   words[lower - 1].lowercased() == "for" { return nil }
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
        "buy", "bought", "paid", "pay", "paying", "spending", "spend", "spends", "spent", "purchased", "outgoings"
    ]

    /// Optional outer result distinguishes an unsupported combination of
    /// operations from a fragment that may inherit the previous operation.
    struct Action { let value: Metric? }
    static func operation(_ keys: [String], comparing: Bool) -> Action? {
        let set = Set(keys)
        let phrase = " " + keys.joined(separator: " ") + " "
        func has(_ words: Set<String>) -> Bool { !set.isDisjoint(with: words) }
        var operations = Set<Metric>()
        if phrase.contains(" if ") && (has(["include"]) || (has(["count"]) && has(["too", "also"]))) {
            return Action(value: nil)
        }
        if has(["count", "many", "often", "number", "frequently"]) { operations.insert(.count) }
        if has(["average", "avg", "mean"]) && !phrase.contains(" i mean ") { operations.insert(.average) }
        if has(["first", "earliest", "oldest", "initial"]) { operations.insert(.first) }
        // A vague date does not identify the latest individual purchase.
        if has(["recent", "recently"]) && !phrase.contains(" most recent ") &&
            !phrase.contains(" most recently ") { return nil }
        if has(["last", "latest", "recent", "recently", "newest"]) { operations.insert(.latest) }
        if has(["low"]) { operations.insert(.smallest) }
        if has(["high"]) { operations.insert(.largest) }
        if has(["smallest", "least", "cheapest", "lowest", "minimum", "min"]) { operations.insert(.smallest) }
        if has(["largest", "biggest", "highest", "priciest", "maximum", "max", "costliest"])
            || set.contains("most") && !has(["recent", "recently"]) { operations.insert(.largest) }
        guard operations.count <= 1 else { return nil }
        if comparing { return operations.isEmpty && !has(["list", "each", "every"]) ? Action(value: .compare) : nil }
        if let value = operations.first { return Action(value: value) }
        if set.contains("much") && !set.contains("how") { return nil }
        if keys.first == "when" { return Action(value: .latest) }
        if keys.first == "did" || keys.first == "have" || keys.first == "any" ||
            ["is", "are", "was", "were"].contains(keys.first ?? "") && set.contains("there")
                || phrase.contains(" do i have ") {
            return Action(value: .exists)
        }
        if has(["show", "display", "see"]) && has(["payments", "purchases", "entries", "transactions"]) &&
            !has(["total", "sum", "much", "amount", "combined"]) { return Action(value: .list) }
        if has(["add"]) && has(["up"]) { return Action(value: .total) }
        if has(["total", "sum", "much", "altogether", "combined", "together", "spending", "cost",
                "come", "came", "went", "amount"]) && !has(["history", "list", "each", "every"]) {
            return Action(value: .total)
        }
        if has(["list", "show", "display", "pull", "see", "take", "history", "each", "every", "everything",
                "buy", "bought", "purchased", "purchases", "entries", "transactions", "payments", "expenses"]) {
            return Action(value: .list)
        }
        if set.contains("what") && set.contains("it") { return Action(value: nil) }
        if has(["spent", "paid", "pay", "spend", "what"]) && !set.contains("about") {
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
        "include", "exclude", "leave", "drop", "add", "restrict", "make", "but",
        "single", "very", "whole", "alone", "comparison", "question", "bring", "date", "again",
        "log", "look", "had", "recording", "stretch", "full", "figure", "grand", "high", "low", "am", "rundown", "either",
        "limit", "filter", "narrow", "down", "break", "into", "toward", "towards", "put"
    ]

    /// Normalize only complete payment expressions. In particular a place
    /// is not a merchant filter. Accept "at the …" only when the entire
    /// remaining phrase is a single confirmed purchase label.
    static func normalizePaymentTerms(_ body: inout [String], known: Set<String>) -> Bool {
        let keys = body.map { $0.lowercased() }
        var result = [String]()
        var index = 0
        while index < keys.count {
            let rest = keys[index...]
            let word = keys[index]
            if rest.starts(with: ["breakdown", "by"]), rest.count >= 3,
               ["transaction", "purchase", "payment"].contains(keys[index + 2]) {
                result += ["list", "transactions"]
                index += 3
                continue
            }
            if word == "at", !rest.starts(with: ["at", "all"]) {
                let token = rest.dropFirst().first == "the" ? 2 : 1
                let name = rest.dropFirst(token).joined(separator: " ")
                guard !name.isEmpty, known.contains(name) else { return false }
                result.append("for")
            } else if word == "separate", let next = rest.dropFirst().first,
                      ["charges", "transactions", "payments", "purchases"].contains(next) {
                result.append("individual")
            } else if ["charge", "charges"].contains(word),
                      rest.dropFirst().first == "for" || result.last?.lowercased() == "individual" {
                result.append("payments")
            } else if word == "bill", index > 0, keys[index - 1] == "per",
                      !Set(keys).isDisjoint(with: ["average", "mean", "avg"]) {
                result.append("payment")
            } else {
                result.append(body[index])
            }
            index += 1
        }
        body = result
        return true
    }

    /// Preserve the entire label if it exists. Only remove a generic
    /// descriptor if doing so resolves to one actual label in this ledger.
    static func resolvedName(_ words: [String], known: Set<String>) -> String? {
        let name = words.joined(separator: " ")
        func matches(_ candidate: String) -> Bool {
            !known.isDisjoint(with: ItemName.spellings(candidate))
        }
        guard !matches(name), words.count > 1 else { return name }
        var candidates = [String]()
        if let last = words.last?.lowercased(),
           ["charge", "charges", "ride", "rides", "order", "orders"].contains(last) {
            candidates.append(words.dropLast().joined(separator: " "))
        }
        if words.first?.lowercased() == "order" {
            candidates.append(words.dropFirst().joined(separator: " "))
        }
        guard !candidates.isEmpty else { return name }
        let confirmed = candidates.filter(matches)
        return confirmed.count == 1 ? confirmed[0] : nil
    }

    /// Keep a label intact when words like "first" or "work" are part of
    /// the noun phrase. Never discard the target and default to all expenses.
    static func labelAwareKeys(_ words: [String], known: Set<String>) -> [String] {
        var keys = words.map { $0.lowercased() }
        let boundaries: Set<String> = [
            "and", ",", "or", "on", "for", "about", "per", "in", "together", "combined", "altogether",
            "instead", "too", "please", "then", "yet", "ever", "time", "last", "did", "do", "have", "compare"
        ]
        for start in keys.indices {
            let marked = start > 0 && ["on", "for", "about", "and", ","].contains(keys[start - 1])
            guard marked || !known.isEmpty else { continue }
            // "Whole" can also modify a time period. Dropping it from
            // "whole milk" would turn a specific request into all milk.
            if marked, ["whole", "regular"].contains(keys[start]) {
                let end = min(start + 3, keys.count)
                if let stop = ((start + 1)..<end).reversed().first(where: {
                    GroceryRecall.contains(keys[start...$0].joined(separator: " "), for: keys[$0])
                }) {
                    for index in start...stop { keys[index] = "" }
                    continue
                }
            }
            if words[start].contains(where: { !$0.isLetter }),
               known.contains(ItemName.key(words[start])), words[start].contains(where: \.isLetter) {
                keys[start] = ""
                continue
            }
            var end = start
            while end < words.count && !boundaries.contains(keys[end])
                && !subjects.contains(keys[end]) && ConversationParser.isLabelWord(words[end][...])
                && !unsupported.contains(keys[end]) {
                end += 1
            }
            guard end > start else { continue }
            let label = keys[start..<end].joined(separator: " ")
            if known.contains(label) || marked && keys[start..<end].contains(where: { ["take", "work", "out"].contains($0) })
                || marked && end - start > 1 && keys[start] == "first" && !grammar.contains(keys[start + 1]) {
                for index in start..<end { keys[index] = "" }
            }
        }
        return keys
    }

    static func selection(_ body: [String], keys: [String], previous: SpendingQuery?,
                          metric: Metric?, comparing: Bool, known: Set<String>) -> Items? {
        let phrase = " " + keys.joined(separator: " ") + " "
        let set = Set(keys)
        let exclude = !set.isDisjoint(with: ["drop", "exclude"]) || (set.contains("leave") && set.contains("out"))
        let include = set.contains("include") || (set.contains("add") && !set.contains("up"))
            || set.contains("if") && set.contains("count") && !set.isDisjoint(with: ["also", "too"])
        let explicitLabel = keys.first == "only" && (phrase.contains(" i logged as ") || phrase.contains(" i recorded as "))
        // Unsupported filters are only safe when part of a confirmed name.
        guard set.isDisjoint(with: ["lately", "separately", "online", "offline"]) else { return nil }
        if set.contains("if") && !include && !comparing { return nil }
        // Counts are of purchases. A quantity, yield or unit count cannot
        // be inferred from the number of matching payments.
        if metric == .count, set.contains("many"),
           set.isDisjoint(with: ["times", "purchases", "payments", "expenses", "entries", "transactions", "receipts"]) {
            if set.contains("get") || set.contains("buy") || set.contains("bought") { return nil }
            if set.contains("of") && !set.contains("those") && !set.contains("them") { return nil }
        }
        if set.contains("two") && !comparing && previous?.namedItems?.count != 2 { return nil }
        if set.contains("both") && previous?.namedItems?.count != 2 && !comparing { return nil }
        let ranking = metric == .largest || metric == .smallest
        let withRank = ranking && [" with the highest ", " with the lowest ", " with the largest ",
                                   " with the smallest ", " with the most ", " with the least "].contains(where: phrase.contains)
        if set.contains("one") && set.contains("go") && !phrase.contains(" in one go ") { return nil }
        if set.contains("limit") && !set.contains("that") && !set.contains("it") { return nil }
        if set.contains("per") && !set.isDisjoint(with: ["day", "week", "month", "year"]) { return nil }
        if set.contains("leave") && !exclude { return nil }
        guard !(include && exclude), keys.count <= 1 || !["and", "or", ",", "the"].contains(keys.last ?? ""),
              !set.contains("or") || keys.first == "or" || metric == .count || metric == .exists || metric == .list,
              !set.contains("by"), !set.contains("but") || set.contains("same"),
              !set.contains("with") || comparing || withRank, !set.contains("per") || set.contains("average"),
              !set.contains("expensive") || set.contains("most") || set.contains("least") else { return nil }
        if let end = keys.last, ["on", "for"].contains(end),
           !phrase.contains(" based on "), !phrase.contains(" paid for "), !phrase.contains(" money on ") && !comparing { return nil }
        // Some modifiers are syntax only inside a complete expression.
        // For example "at all" has no merchant, whereas "at <shop>" does.
        func syntax(_ word: String, at index: Int) -> Bool {
            if grammar.contains(word) || subjects.contains(word) { return true }
            switch word {
            case "with": return withRank
            case "they": return phrase.contains(" they add up ")
            case "as", "well": return phrase.contains(" as well ")
            case "if": return include || comparing
            case "go": return phrase.contains(" in one go ")
            case "so", "far": return phrase.contains(" so far ")
            case "want", "need": return index == 0 || phrase.contains(" i ")
            case "across": return !set.isDisjoint(with: ["all", "those", "these", "two", "everything"])
            case "totals": return comparing
            case "buying": return index > 0 && ["record", "logged", "log"].contains(keys[index - 1])
            case "over": return !set.isDisjoint(with: ["same", "that", "those"])
            case "during": return set.contains("those")
            case "price": return ranking || metric == .average
            case "size": return phrase.contains(" average size ")
            case "file": return phrase.contains(" on file ")
            case "its", "own": return phrase.contains(" on its own ")
            case "compare", "difference", "between", "more", "less", "higher", "lower", "stack": return comparing
            case "at": return phrase.contains(" at all ")
            case "two": return comparing || previous?.namedItems?.count == 2
            default: return false
            }
        }

        var names = [String]()
        var label = [String]()
        var separated = false
        func finish() -> Bool {
            if label.isEmpty { return true }
            if explicitLabel {
                names.append(label.joined(separator: " "))
            } else {
                guard let name = resolvedName(label, known: known) else { return false }
                names.append(name)
            }
            label = []
            separated = false
            return true
        }
        for (index, key) in keys.enumerated() {
            // A confirmed compound name such as "Disney Plus" was already
            // protected by labelAwareKeys. Otherwise require both operands.
            if key == "plus" {
                guard !label.isEmpty, index + 1 < keys.count,
                      !syntax(keys[index + 1], at: index + 1),
                      !["plus", "and", ",", "or"].contains(keys[index + 1]) else { return nil }
            }
            if key == "and" || key == "," || key == "or" || key == "plus" {
                guard finish() else { return nil }
                separated = true
                continue
            }
            if explicitLabel, let asIndex = keys.firstIndex(of: "as"), index <= asIndex { continue }
            if syntax(key, at: index) {
                guard finish() else { return nil }
                continue
            }
            // Unknown scope qualifiers must not turn into an all-items answer.
            guard key.isEmpty || ConversationParser.isLabelWord(body[index][...]),
                  !unsupported.contains(key), names.isEmpty || separated,
                  !(index + 1 < keys.count && ["paid", "pay", "buy", "bought", "spent", "spend"].contains(keys[index + 1]))
            else { return nil }
            label.append(body[index])
        }
        guard finish() else { return nil }
        if names.isEmpty, !comparing, set.isDisjoint(with: ["those", "that", "it", "everything", "anything", "average", "all"]),
           [" spend on ", " spent on ", " pay for ", " paid for "].contains(where: phrase.contains),
           !phrase.contains(" thing i paid for ") { return nil }
        if explicitLabel && names.isEmpty { return nil }
        if set.contains("those") || set.contains("these"), let original = previous?.namedItems {
            // Match a plural pronoun back to a displayed item, never strip
            // a final s from a stored label or a standalone question.
            names = names.map { name in
                original.first { ItemName.key($0) + "s" == ItemName.key(name) } ?? name
            }
        }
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
        "tax", "fees", "trips", "payer", "merchant", "category", "categories", "shop", "store", "charged",
        "cash", "card", "afford", "left", "payday", "morning", "afternoon", "evening", "night",
        "spring", "summer", "autumn", "fall", "winter", "week", "weeks", "month", "months", "year", "years",
        "day", "days", "weekend", "since", "past", "other", "regular", "maybe", "cheaper", "anyone",
        "where", "why", "who", "whose", "than", "difference", "less", "between", "ago", "until",
        "except", "excluding", "including", "outside", "under", "above", "below", "within", "during",
        "around", "approx", "roughly", "median", "daily", "weekly", "monthly", "yearly"
    ]
}
