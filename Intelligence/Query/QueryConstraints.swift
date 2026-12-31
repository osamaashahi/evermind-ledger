import Foundation

/// Signals about what an item/date query can and cannot express. The
/// text has already had matched item names and calendar phrases removed.
extension Evidence {
    var constraints: Set<String> {
        let words = Set(tokens)
        let phrase = " " + tokens.joined(separator: " ") + " "
        func any(_ group: [String]) -> Bool { !words.isDisjoint(with: group) }
        func contains(_ groups: [String]) -> Bool {
            groups.contains { phrase.contains(" " + $0 + " ") }
        }

        var flags = Set<String>()
        if history.last == nil && any(["that", "these", "those", "it", "them", "same", "both"]) &&
            mentions.isEmpty && dates.isEmpty {
            flags.insert("noAntecedent")
        }
        if any(["who", "where", "whose", "why", "payer", "someone", "anyone",
                "he", "she", "his", "her", "their", "ours", "theirs", "husband", "wife", "friend",
                "family", "partner", "roommate", "people", "person"]) {
            flags.insert("attribution")
        }
        if any(["merchant", "shop", "store", "business", "vendor", "location", "place", "station", "near",
                "brand", "category", "categories", "address", "neighborhood", "downtown"]) {
            flags.insert("merchant")
        }
        if any(["account", "bank", "wallet", "card", "credit", "debit", "cash", "method",
                "online", "transfer", "contactless", "app", "via", "channel", "currency"]) {
            flags.insert("paymentMethod")
        }
        if any(["budget", "budgeted", "allowance", "limit", "overspend", "afford", "overspent", "refund",
                "salary", "income", "owe", "debt", "discount", "tax", "split", "reimbursement", "reimbursed",
                "share", "percent", "percentage", "unplanned", "remaining", "balance", "saved", "save"]) {
            flags.insert("otherAmount")
        }
        if any(["forecast", "predict", "tomorrow", "will", "should", "would", "suppose", "planning"]) ||
            contains(["could i spend", "set aside", "next week", "next month", "next year"]) {
            flags.insert("hypothetical")
        }
        if any(["before", "after", "sunset", "sunrise", "noon", "holiday", "birthday", "payday", "am",
                "pm", "hour", "hours", "minutes", "morning", "afternoon", "evening", "night", "midnight"]) ||
            contains(["what time", "time of day"]) {
            flags.insert("timeFilter")
        }
        if tokens.contains(where: { $0.contains(where: \.isNumber) }) { flags.insert("unboundNumber") }
        if any(["less", "above", "below", "under", "exactly", "minimum", "maximum", "between"]) {
            flags.insert("threshold")
        }
        if any(["recurring", "usually", "regular", "regularly", "typical", "median", "frequency", "distinct",
                "different", "daily", "weekly", "monthly", "yearly", "weekday", "weekdays", "weekends"]) ||
            contains(["per day", "per week", "per month", "each day", "each week", "each month",
                      "every day", "every week", "every month", "group by", "grouped by"]) {
            flags.insert("grouping")
        }
        if any(["excluding", "except", "exclude", "without"]) &&
            !Set(mentions).isSubset(of: history.last?.primary.names ?? []) { flags.insert("invalidRemoval") }
        if any(["not", "never", "besides", "wasn't", "wasnt", "didn't", "didnt"]) ||
            contains(["apart from", "other than", "anything but", "everything but"]) ||
            (history.last?.primary.names.isEmpty != false && any(["exclude", "excluding", "without", "except"])) {
            flags.insert("negation")
        }
        // Per transaction is supported. A price per physical unit is not.
        for (i, word) in tokens.enumerated() {
            let tail = tokens.dropFirst(i + 1)
            if word == "of" && tail.first != "@item" && i > 0 && ["count", "number"].contains(tokens[i-1]),
               !Set(tail.prefix(3)).isDisjoint(with: ["in", "of", "per"]) {
                flags.insert("unknownMeasure")
            }
            if word == "per" && Set(tail.prefix(2)).isDisjoint(with: ["entry", "transaction", "payment", "purchase",
                                                                      "time", "expense", "charge", "receipt"]) {
                flags.insert("unit")
            }
            if word == "of" && tail.first == "@item" && i > 0 &&
                !["list", "all", "total", "price", "cost", "amount", "instead", "either", "both", "purchase",
                  "purchases", "sum", "average", "expense", "expenses", "history", "breakdown"].contains(tokens[i - 1]) {
                flags.insert("unknownMeasure")
            }
            if word == "at" && !["all", "once", "a", "my", "what", "which", "least", "most"].contains(tail.first ?? "") {
                flags.insert("location")
            }
            if ["did", "has", "does"].contains(word), let subject = tail.first, !["i", "you", "that", "those", "it", "this", "these", "they", "each"].contains(subject),
               !Set(tail.prefix(4)).isDisjoint(with: ["pay", "spend", "paid", "buy", "purchase", "cover"]) {
                flags.insert("otherSubject")
            }
        }
        let requests = [["total", "sum"], ["count", "number"], ["average", "mean", "avg"],
                        ["first", "earliest"], ["last", "latest"], ["highest", "maximum", "biggest"],
                        ["lowest", "minimum", "smallest"]]
        if any(["and", "plus"]) && requests.filter(any).count > 1 {
            flags.insert("multipleResults")
        }
        return flags
    }
}
