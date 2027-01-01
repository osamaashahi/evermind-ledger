import XCTest
@testable import Evermind

final class QuestionDateTests: XCTestCase {
    private let day = "2026-07-15" // Wednesday

    private func check(_ phrases: [String], _ from: String, _ until: String, on captured: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
        for phrase in phrases {
            XCTAssertEqual(QuestionDates.parse(phrase, day: captured ?? day, locale: Locale(identifier: "en_US")),
                           QuestionDates.Range(from: from, until: until), phrase, file: file, line: line)
        }
    }

    func testCivilDaysAndRollingWindowsUseCaptureDay() {
        check(["today", "Today so far", "TODAY"], day, "2026-07-16")
        check(["yesterday", "the last day"], "2026-07-14", day)
        check(["the day before yesterday", "two days ago"], "2026-07-13", "2026-07-14")
        check(["a week ago"], "2026-07-08", "2026-07-09")
        check(["over the last 7 days", "past seven days"], "2026-07-09", "2026-07-16")
        check(["seven days up to and including today", "today and the six days before it", "7 days ending on today"],
              "2026-07-09", "2026-07-16")
        check(["yesterday and 4 days before it", "five days through July 14"], "2026-07-10", "2026-07-15")
        check(["3 days ending March 1"], "2024-02-28", "2024-03-02", on: "2024-03-02")
        check(["in the previous 7 days"], "2026-07-08", day)
        check(["last 30 days"], "2026-06-16", "2026-07-16")
        check(["today"], "2024-02-29", "2024-03-01", on: "2024-02-29")
        check(["yesterday"], "2024-02-29", "2024-03-01", on: "2024-03-01")
        check(["day before yesterday"], "2025-12-30", "2025-12-31", on: "2026-01-01")
    }

    func testRegionalWeekBoundariesForLiveQuestions() {
        let input = ChatInput(text: "How much did I spend this week?", day: day)
        for (first, start) in [(1, "2026-07-12"), (2, "2026-07-13"), (7, "2026-07-11")] {
            let query = ConversationParser.lookup(input, known: [], firstWeekday: first)
            XCTAssertEqual(query.from, start)
            XCTAssertEqual(query.until, "2026-07-16")
            XCTAssertEqual(ConversationParser.journalRoute(input, known: [], firstWeekday: first), .query(query))
            XCTAssertEqual(QuestionDates.parse("last week", day: day, firstWeekday: first)?.until, start)
            XCTAssertEqual(QuestionDates.parse("last 7 days", day: day, firstWeekday: first)?.from, "2026-07-09")
        }
        XCTAssertEqual(QuestionDates.parse("this Sunday", day: day, firstWeekday: 1)?.from, "2026-07-12")
        XCTAssertNil(QuestionDates.parse("this Sunday", day: day, firstWeekday: 2))
    }

    func testWeekendUsesRegionIndependentlyOfWeekStart() {
        let fridaySaturday = Locale(identifier: "ar_SA")
        for first in [1, 2, 7] {
            let completed = QuestionDates.parse("last weekend", day: day, firstWeekday: first, locale: fridaySaturday)
            XCTAssertEqual(completed, .init(from: "2026-07-10", until: "2026-07-12"))
            let partial = QuestionDates.parse("this weekend", day: "2026-07-10", firstWeekday: first, locale: fridaySaturday)
            XCTAssertEqual(partial, .init(from: "2026-07-10", until: "2026-07-11"))
        }
        XCTAssertNil(QuestionDates.parse("this weekend", day: "2026-07-12", locale: fridaySaturday))
        XCTAssertEqual(QuestionDates.parse("last weekend", day: "2026-07-10", locale: fridaySaturday),
                       .init(from: "2026-07-03", until: "2026-07-05"))
        XCTAssertEqual(QuestionDates.parse("weekend", day: "2026-07-12", locale: fridaySaturday),
                       .init(from: "2026-07-10", until: "2026-07-12"))
        XCTAssertEqual(QuestionDates.parse("last weekend", day: day, locale: Locale(identifier: "fa_IR")),
                       .init(from: "2026-07-10", until: "2026-07-11"))
    }

    func testWeeksStartOnMondayAndWeekendsAreSaturdaySunday() {
        check(["week to date", "so far this week", "this week so far", "this week"], "2026-07-13", "2026-07-16")
        check(["last week", "previous week", "during the prior week"], "2026-07-06", "2026-07-13")
        check(["the last two weeks"], "2026-06-29", "2026-07-13")
        check(["over the weekend", "last weekend"], "2026-07-11", "2026-07-13")
        check(["this weekend"], "2026-07-11", "2026-07-12", on: "2026-07-11")
        check(["this weekend", "weekend"], "2026-07-11", "2026-07-13", on: "2026-07-12")
        check(["last weekend"], "2026-07-04", "2026-07-06", on: "2026-07-12")
        check(["this week"], "2026-07-13", "2026-07-14", on: "2026-07-13")
        check(["on Friday", "last Friday", "fri"], "2026-07-10", "2026-07-11")
        check(["last Wednesday"], "2026-07-08", "2026-07-09")
        check(["Wednesday", "this Wed"], day, "2026-07-16")
        check(["last week"], "2025-12-22", "2025-12-29", on: "2026-01-01")
    }

    func testMonthYearLeapAndPartialPeriods() {
        check(["this month", "month to date", "July", "in Jul 2026", "this month so far"], "2026-07-01", "2026-07-16")
        check(["last month", "June", "in June", "previous month"], "2026-06-01", "2026-07-01")
        check(["in the last three months"], "2026-04-01", "2026-07-01")
        check(["last July"], "2025-07-01", "2025-08-01")
        check(["last month"], "2024-02-01", "2024-03-01", on: "2024-03-31")
        check(["last month"], "2025-12-01", "2026-01-01", on: "2026-01-11")
        check(["this year", "2026", "year to date"], "2026-01-01", "2026-07-16")
        check(["last year", "2025", "in 2025"], "2025-01-01", "2026-01-01")
    }

    func testExplicitDatesAndInclusiveSpans() {
        check(["February 29, 2024", "Feb 29th 2024", "29 February 2024", "on the 29th of February 2024",
               "2024-02-29"], "2024-02-29", "2024-03-01")
        check(["since Monday", "from Monday to today", "between July 13 and July 15"], "2026-07-13", "2026-07-16")
        check(["since the start of last month"], "2026-06-01", "2026-07-16")
        check(["since the beginning of the year"], "2026-01-01", "2026-07-16")
        check(["June 1 to 8", "1 to 8 June", "between June 1st and Jun 8", "from June 1 through June 8",
               "2026-06-01 - 2026-06-08"], "2026-06-01", "2026-06-09")
        check(["from Oct 31 to Nov 2, 2024", "from Oct 31, 2024 to Nov 2"], "2024-10-31", "2024-11-03")
        check(["March 3 to 8, 2024"], "2024-03-03", "2024-03-09")
        check(["between March and April 2025"], "2025-03-01", "2025-05-01")
        check(["from 2025-12-31 through 2026-01-01"], "2025-12-31", "2026-01-02")
        check(["between March and May"], "2026-03-01", "2026-06-01")
    }

    func testMalformedUnclearOrFutureDatesNeverResolve() {
        for phrase in ["", "last", "June 31", "Feb 29", "2/3/24", "2-3-2024", "July 3th", "January zero",
                       "2026-02-29", "2026-7-02", "last 0 days", "past days", "seven days ending last month", "0 days ending today", "last 3 year", "last -4 days", "last 999999999999999999999 days",
                       "June 14 through", "between Monday and", "between yesterday and Friday", "since tomorrow",
                       "from 2026-02-01 to 2026-02-30", "today and last month", "last Friday and today",
                       "coffee yesterday", "last night", "24 hours ago", "this Friday", "this weekend",
                       "tomorrow", "2026-07-16", "July 16", "December", "2027", "next month"] {
            XCTAssertNil(QuestionDates.parse(phrase, day: day, locale: Locale(identifier: "en_US")), phrase)
        }
        XCTAssertNil(QuestionDates.parse("yesterday", day: "2026-02-29"))
        XCTAssertNil(QuestionDates.parse("yesterday", day: "0001-01-01"))
    }
}
