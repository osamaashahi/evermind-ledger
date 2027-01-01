import Foundation

/// A calendar phrase is always resolved against the message's original civil
/// day. GMT is only the arithmetic frame for date keys, never the user's zone.
enum QuestionDates {
    struct Range: Equatable, Sendable {
        let from: String
        let until: String
    }

    private static func names(_ labels: [String], start: Int) -> [String: Int] {
        var result = [String: Int]()
        for (index, label) in labels.enumerated() {
            result[label] = index + start
            result[String(label.prefix(3))] = index + start
        }
        return result
    }

    private static let weekdays = names([
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"
    ], start: 0)
    private static let months = names([
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december"
    ], start: 1)
    private static let counts = [
        "a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
        "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17,
        "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "sixty": 60, "ninety": 90
    ]
    private static let starts: Set<String> = [
        "today", "yesterday", "day", "week", "weekend", "month", "year", "this", "last",
        "past", "previous", "prior", "current", "since", "from", "between", "so", "all"
    ]

    static func namedDayOrMonth(_ word: String) -> Bool {
        months[word] != nil || weekdays[word] != nil
    }

    static func canStart(_ word: String) -> Bool {
        starts.contains(word) || word.first?.isNumber == true || counts[word] != nil || namedDayOrMonth(word)
    }

    /// Input must be the entire date expression. Unrecognized or incomplete
    /// ranges never degrade to a single endpoint or a wider default.
    static func parse(_ phrase: String, day: String, firstWeekday: Int = 2,
                      locale: Locale = .autoupdatingCurrent) -> Range? {
        guard phrase.utf8.count <= 160 else { return nil }
        var words = phrase.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if let head = words.first, ["on", "in", "over", "during", "for", "throughout"].contains(head) {
            words.removeFirst()
        }
        if words.first == "the" { words.removeFirst() }
        guard let first = words.first, canStart(first),
              let reader = Reader(day: day, firstWeekday: firstWeekday, locale: locale) else { return nil }
        return reader.resolve(words)
    }

    private static func digits(_ word: String) -> Int? {
        guard word.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(word)
    }

    private static func dayNumber(_ word: String) -> Int? {
        let prefix = word.prefix(while: \.isNumber)
        guard prefix.count <= 2, let value = digits(String(prefix)), (1...31).contains(value) else { return nil }
        let suffix = word.dropFirst(prefix.count)
        if suffix.isEmpty { return value }
        let expected: String
        switch value {
        case 1, 21, 31: expected = "st"
        case 2, 22: expected = "nd"
        case 3, 23: expected = "rd"
        default: expected = "th"
        }
        return suffix == expected ? value : nil
    }

    private struct Reader {
        let calendar: Calendar
        let today: Date
        let tomorrow: Date
        let year: Int

        init?(day: String, firstWeekday: Int, locale: Locale) {
            guard (1...7).contains(firstWeekday) else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            calendar.timeZone = .gmt
            calendar.firstWeekday = firstWeekday
            guard let today = PurchaseDay.date(day, zone: .gmt),
                  let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
                  calendar.component(.year, from: tomorrow) <= 9999 else { return nil }
            self.calendar = calendar
            self.today = today
            self.tomorrow = tomorrow
            year = calendar.component(.year, from: today)
        }

        func resolve(_ words: [String]) -> Range? {
            if words.first == "since" {
                var tail = Array(words.dropFirst())
                if tail.first == "the" { tail.removeFirst() }
                if tail.starts(with: ["start", "of"]) || tail.starts(with: ["beginning", "of"]) {
                    tail.removeFirst(2)
                    if tail.first == "the" { tail.removeFirst() }
                    if tail.count == 1, ["week", "month", "year"].contains(tail[0]) { tail.insert("this", at: 0) }
                }
                guard let start = period(tail) else { return nil }
                return Range(from: start.from, until: PurchaseDay.key(tomorrow, zone: .gmt))
            }
            // A rolling window can end on any one civil day. The day
            // named by the user counts once, including across leap days.
            if words.count > 3, words[1] == "days", let count = quantity(words[0]) {
                let tail = words.dropFirst(2)
                for ending in [["up", "to", "and", "including"], ["ending", "on"], ["ending"], ["through"]] {
                    if tail.starts(with: ending) {
                        return window(ending: Array(tail.dropFirst(ending.count)), daysBefore: count - 1)
                    }
                }
            }
            if let join = words.firstIndex(of: "and"), words.suffix(3) == ["days", "before", "it"] {
                var number = words[(join + 1)...].dropLast(3)
                if number.first == "the" { number = number.dropFirst() }
                guard number.count == 1, let value = number.first, let count = quantity(value) else { return nil }
                return window(ending: Array(words.prefix(join)), daysBefore: count)
            }
            if words.suffix(2) == ["to", "date"] { return period(words) }
            let between = words.first == "between"
            let delimiters = between ? ["and"] : ["to", "through", "until", "–", "-"]
            if let separator = words.firstIndex(where: delimiters.contains) {
                var left = Array(words.prefix(separator))
                var right = Array(words.dropFirst(separator + 1))
                if between || words.first == "from" { left.removeFirst() }
                if left.first == "the" { left.removeFirst() }
                if right.first == "the" { right.removeFirst() }
                guard !left.isEmpty, !right.isEmpty else { return nil }

                // Share the month and year in expressions such as "March 3 to 8,
                // 2024". Never default one end to an unrelated capture year.
                let leftYear = removeYear(&left)
                let rightYear = removeYear(&right)
                if right.count == 1, dayNumber(right[0]) != nil,
                   left.count == 2, months[left[0]] != nil, dayNumber(left[1]) != nil {
                    right.insert(left[0], at: 0)
                } else if left.count == 1, dayNumber(left[0]) != nil,
                          right.count == 2, dayNumber(right[0]) != nil, months[right[1]] != nil {
                    left.append(right[1])
                }
                if let y = leftYear ?? rightYear, left.contains(where: { months[$0] != nil }) { left.append(y) }
                if let y = rightYear ?? leftYear, right.contains(where: { months[$0] != nil }) { right.append(y) }
                guard let lower = period(left), let upper = period(right), lower.from < upper.until,
                      lower.until <= upper.until else { return nil }
                return Range(from: lower.from, until: upper.until)
            }
            return period(words)
        }

        private func removeYear(_ words: inout [String]) -> String? {
            guard words.count > 1, let year = words.last, year.count == 4, digits(year) != nil,
                  words.contains(where: { months[$0] != nil }) ||
                    (words.count == 2 && dayNumber(words[0].trimmingCharacters(in: CharacterSet(charactersIn: ","))) != nil)
            else { return nil }
            words.removeLast()
            if words[words.count - 1].last == "," { words[words.count - 1].removeLast() }
            return year
        }

        private func period(_ original: [String]) -> Range? {
            var words = original
            if words.starts(with: ["so", "far"]) || words.starts(with: ["all", "of"]) { words.removeFirst(2) }
            if words.suffix(2) == ["so", "far"] { words.removeLast(2) }
            if words.count == 3, words.suffix(2) == ["to", "date"] {
                words = ["this", words[0]]
            }
            guard let first = words.first, let last = words.last else { return nil }
            switch words {
            case ["today"]: return single(today)
            case ["yesterday"]: return single(move(.day, -1))
            case ["day", "before", "yesterday"]: return single(move(.day, -2))
            default: break
            }

            // Monday is zero. A bare weekday includes today. "Last Friday"
            // always means a Friday strictly before the captured day.
            let weekday = calendar.component(.weekday, from: today)
            let index = (weekday + 5) % 7
            let weekOffset = (weekday - calendar.firstWeekday + 7) % 7
            let prior = ["last", "previous", "prior", "past"].contains(first)
            let current = first == "this" || first == "current"
            if let target = weekdays[last], words.count == 1 || (words.count == 2 && (prior || current)) {
                var distance = target - index
                if current {
                    let relative = (target + 2 - calendar.firstWeekday + 7) % 7
                    distance = relative - weekOffset
                }
                if !current && (distance > 0 || (prior && distance == 0)) { distance -= 7 }
                return single(move(.day, distance))
            }
            if last == "weekend", words.count == 1 || (words.count == 2 && (prior || current)) {
                return weekend(prior: prior, current: current)
            }
            if words.count == 3, words[2] == "ago", let count = quantity(first),
               count == 1 || words[1].hasSuffix("s") {
                switch words[1] {
                case "day", "days": return single(move(.day, -count))
                case "week", "weeks": return single(move(.day, -count * 7))
                default: return nil
                }
            }
            if (current || prior), words.count == 2 || (prior && words.count == 3) {
                guard let count = words.count == 2 ? 1 : quantity(words[1]),
                      words.count == 3 || !last.hasSuffix("s"),
                      count == 1 || last.hasSuffix("s") else { return nil }
                // Rolling days include the capture day. Larger prior periods
                // are complete calendar units immediately before the current one.
                switch last {
                case "day", "days":
                    let excludeToday = first == "previous" || first == "prior" || words.count == 2 && prior
                    let end = excludeToday ? today : tomorrow
                    return span(move(.day, -count, from: end), end)
                case "week", "weeks":
                    let start = move(.day, -weekOffset)
                    return current ? span(start, tomorrow) : span(move(.day, -weekOffset - 7 * count), start)
                case "month", "months":
                    guard let start = move(.day, 1 - calendar.component(.day, from: today)) else { return nil }
                    return current ? span(start, tomorrow) : span(move(.month, -count, from: start), start)
                case "year", "years":
                    return current ? span(date(year, 1, 1), tomorrow) : span(date(year - count, 1, 1), date(year, 1, 1))
                default:
                    guard words.count == 2, let number = months[last] else { return nil }
                    let back = prior && number >= calendar.component(.month, from: today)
                    return wholeMonth(year: back ? year - 1 : year, month: number)
                }
            }
            return explicit(words)
        }

        private func window(ending words: [String], daysBefore: Int) -> Range? {
            guard let end = period(words), let day = PurchaseDay.date(end.from, zone: .gmt),
                  single(day) == end else { return nil }
            return span(move(.day, -daysBefore, from: day), move(.day, 1, from: day))
        }

        private func quantity(_ text: String) -> Int? {
            guard let count = counts[text] ?? digits(text), (1...(year * 366)).contains(count) else { return nil }
            return count
        }

        /// Numeric dates must use ISO order. Named dates without a year use
        /// the captured year. No silent rollover from a future or invalid day.
        private func explicit(_ original: [String]) -> Range? {
            var words = original
            if words.count == 1 {
                let word = words[0]
                if word.contains("-") { return single(PurchaseDay.date(word, zone: .gmt)) }
                if word.count == 4, let value = digits(word) {
                    return span(date(value, 1, 1), date(value + 1, 1, 1))
                }
            }
            let requestedYear = removeYear(&words).flatMap(digits) ?? year
            if words.count == 1, let m = months[words[0]] { return wholeMonth(year: requestedYear, month: m) }
            if words.count == 3, words[1] == "of" { words.remove(at: 1) }
            guard words.count == 2 else { return nil }
            if let m = months[words[0]], let d = dayNumber(words[1]) { return single(date(requestedYear, m, d)) }
            if let d = dayNumber(words[0]), let m = months[words[1]] { return single(date(requestedYear, m, d)) }
            return nil
        }

        // Resolve complete civil dates, independent of the user's first weekday.
        // Check each day because some regions have a single weekend day.
        private func weekend(prior: Bool, current: Bool) -> Range? {
            func isWeekend(_ offset: Int) -> Bool {
                guard let date = move(.day, offset) else { return false }
                return calendar.isDateInWeekend(date)
            }
            let todayIsWeekend = isWeekend(0)
            if current && !todayIsWeekend { return nil }
            // "Last weekend" excludes an in-progress weekend. Bare "weekend"
            // includes the current weekend through today, or the last completed one.
            let skip = prior && todayIsWeekend ? 7 : 0
            guard let back = (skip..<(skip + 7)).first(where: { isWeekend(-$0) }) else { return nil }
            var start = -back
            var end = start + 1
            while end - start < 7 && isWeekend(start - 1) { start -= 1 }
            while end - start < 7 && end <= 0 && isWeekend(end) { end += 1 }
            return span(move(.day, start), move(.day, end))
        }

        private func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            guard (1...9999).contains(year) else { return nil }
            return PurchaseDay.date(String(format: "%04d-%02d-%02d", year, month, day), zone: .gmt)
        }

        private func wholeMonth(year: Int, month: Int) -> Range? {
            guard let start = date(year, month, 1) else { return nil }
            return span(start, move(.month, 1, from: start))
        }

        private func move(_ unit: Calendar.Component, _ n: Int, from date: Date? = nil) -> Date? {
            calendar.date(byAdding: unit, value: n, to: date ?? today)
        }

        private func single(_ date: Date?) -> Range? {
            guard let date else { return nil }
            return span(date, move(.day, 1, from: date))
        }

        private func span(_ start: Date?, _ end: Date?) -> Range? {
            guard let start, let end, calendar.component(.era, from: start) == 1,
                  start < end, start <= today else { return nil }
            return Range(from: PurchaseDay.key(start, zone: .gmt), until: PurchaseDay.key(min(end, tomorrow), zone: .gmt))
        }
    }
}
