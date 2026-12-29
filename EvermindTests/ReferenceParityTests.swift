#if SWIFT_PACKAGE
import Foundation
import SQLite3
import XCTest

// The original Python scenarios, replayed through Swift bindings. This schema belongs
// only to the reference suite. No app import, resources, or shipping database access.
private let memory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Memory")
private let february = "2026-02-01"
private let march = "2026-03-01"
private typealias Row = [String: String]

private struct SQLiteFailure: Error {
    let code: Int32
    let message: String
}

private final class ReferenceDB {
    let handle: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]

    init(_ url: URL) throws {
        var raw: OpaquePointer?
        let status = sqlite3_open(url.path, &raw)
        guard status == SQLITE_OK, let raw else {
            sqlite3_close(raw)
            throw SQLiteFailure(code: status, message: "Could not open reference fixture")
        }
        handle = raw
        try script("PRAGMA foreign_keys=ON; PRAGMA recursive_triggers=ON; PRAGMA synchronous=FULL;")
        XCTAssertEqual(try run("PRAGMA journal_mode=WAL").first?["journal_mode"], "wal")
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close(handle)
    }

    private func check(_ status: Int32) throws {
        if status != SQLITE_OK {
            throw SQLiteFailure(code: status, message: String(cString: sqlite3_errmsg(handle)))
        }
    }

    func script(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    @discardableResult
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try script("BEGIN")
        do {
            let value = try body()
            try script("COMMIT")
            return value
        } catch {
            try script("ROLLBACK")
            throw error
        }
    }

    // Cache one statement per file so the 10,000-entry case exercises rebinding too.
    @discardableResult
    func run(_ name: String, _ bindings: [String: Any?] = [:]) throws -> [Row] {
        let statement: OpaquePointer
        if let cached = statements[name] {
            statement = cached
        } else {
            let sql = name.hasSuffix(".sql")
                ? try String(contentsOf: memory.appendingPathComponent(name), encoding: .utf8) : name
            var raw: OpaquePointer?
            try check(sqlite3_prepare_v2(handle, sql, -1, &raw, nil))
            statement = try XCTUnwrap(raw)
            statements[name] = statement
        }
        defer { sqlite3_reset(statement) }
        try check(sqlite3_clear_bindings(statement))
        XCTAssertEqual(Int(sqlite3_bind_parameter_count(statement)), bindings.count)
        for (key, value) in bindings {
            let index = sqlite3_bind_parameter_index(statement, ":" + key)
            switch value {
            case nil: try check(sqlite3_bind_null(statement, index))
            case let n as Int: try check(sqlite3_bind_int64(statement, index, Int64(n)))
            case let n as Int64: try check(sqlite3_bind_int64(statement, index, n))
            case let n as Double: try check(sqlite3_bind_double(statement, index, n))
            case let text as String:
                try check(sqlite3_bind_text(statement, index, text, Int32(text.utf8.count),
                                            unsafeBitCast(-1, to: sqlite3_destructor_type.self)))
            default: throw SQLiteFailure(code: SQLITE_MISMATCH, message: "Unknown binding \(key)")
            }
        }
        var rows: [Row] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return rows }
            if status != SQLITE_ROW { try check(status) }
            var row: Row = [:]
            for i in 0..<sqlite3_column_count(statement) {
                if let bytes = sqlite3_column_text(statement, i) {
                    row[String(cString: sqlite3_column_name(statement, i))] = String(cString: bytes)
                }
            }
            rows.append(row)
        }
    }
}

private struct Answer {
    let rows: [Row]
    subscript(kind: String) -> [Row] { rows.filter { $0["kind"] == kind } }
    var totals: [String: Int64] {
        get throws {
            var result: [String: Int64] = [:]
            for row in self["subtotal"] {
                let code = try XCTUnwrap(row["currency"])
                XCTAssertNil(result[code])
                result[code] = try XCTUnwrap(row["amount_minor"].flatMap(Int64.init))
            }
            return result
        }
    }
    var sources: [String] {
        self["purchase"].map { ($0["message_id"] ?? "") + "/" + ($0["part"] ?? "") }.sorted()
    }
}

final class ReferenceParityTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var url: URL { directory.appendingPathComponent("reference.sqlite") }
    private var db: ReferenceDB!

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        db = try ReferenceDB(url)
        try db.script(String(contentsOf: memory.appendingPathComponent("001_expenses.sql"), encoding: .utf8))
    }

    override func tearDownWithError() throws {
        defer {
            db = nil
            try? FileManager.default.removeItem(at: directory)
        }
        if let db {
            XCTAssertEqual(try db.run("PRAGMA integrity_check"), [["integrity_check": "ok"]])
            XCTAssertTrue(try db.run("PRAGMA foreign_key_check").isEmpty)
        }
    }

    private func reopen() throws {
        db = nil
        db = try ReferenceDB(url)
    }

    private func rejected<T>(file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> T) {
        XCTAssertThrowsError(try db.transaction(body), file: file, line: line) { error in
            XCTAssertEqual((error as? SQLiteFailure)?.code, SQLITE_CONSTRAINT, file: file, line: line)
        }
    }

    private func receive(_ id: String, _ body: String, thread: String = "a", clock: Int = 123,
                         reply: String? = nil) throws {
        try db.run("receive.sql", ["id": id, "body": body, "thread_id": thread, "received_ms": clock,
                                   "time_zone": "UTC", "locale": "en", "reply_to": reply])
    }

    @discardableResult
    private func stage(_ id: String, _ item: String, part: Int = 0, day: String = february,
                       target: Int64? = nil) throws -> String {
        let key = "\(id)/\(part)"
        try db.run("stage.sql", ["id": key, "message_id": id, "part": part, "item_key": item,
                                 "paid_day": day, "expected_revision": target, "reason": "review"])
        return key
    }

    @discardableResult
    private func decide(_ key: String, _ evidence: String, _ item: String? = nil, _ amount: Any? = nil,
                        day: String = february, currency: String = "EUR", action: String = "save",
                        target: Int64? = nil) throws -> Int64 {
        try db.run("decide.sql", ["proposal_id": key, "evidence_id": evidence, "action": action,
                                  "decided_ms": 456, "item_key": item, "amount_minor": amount,
                                  "paid_day": action == "save" ? day : nil,
                                  "currency": action == "save" ? currency : nil, "replaces": target])
        return sqlite3_last_insert_rowid(db.handle)
    }

    private func seal(_ id: String) throws {
        try db.run("finish.sql", ["message_id": id])
    }

    @discardableResult
    private func save(_ id: String, _ item: String, _ amount: Int64, day: String = february,
                      currency: String = "EUR", thread: String = "a", target: Int64? = nil) throws -> Int64 {
        try receive(id, "Paid \(amount) minor units for \(item)", thread: thread)
        return try db.transaction {
            let key = try stage(id, item, day: day, target: target)
            let seq = try decide(key, id, item, amount, day: day, currency: currency, target: target)
            try seal(id)
            return seq
        }
    }

    private func read(_ items: String..., start: String? = nil, end: String? = nil,
                      through: Int64? = nil, reader: ReferenceDB? = nil) throws -> Answer {
        let json = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        let connection = try XCTUnwrap(reader ?? db)
        return Answer(rows: try connection.run("spending.sql", [
            "items": json, "start_day": start, "end_day": end, "through": through
        ]))
    }

    func testEqualPriceDistractorAndDuplicateNames() throws {
        try save("one", "onions", 34000)
        try save("two", "carrots", 28000, thread: "b")
        try save("wrong", "flour", 28000)
        let answer = try read("onions", "carrots", "onions")
        XCTAssertEqual(try answer.totals, ["EUR": 62000])
        XCTAssertEqual(answer.sources, ["one/0", "two/0"])
        XCTAssertTrue(answer["missing"].isEmpty)
        try save("third", "onions", 5000)
        XCTAssertEqual(try read("onions", "carrots").totals, ["EUR": 67000])
    }

    func testUnknownNameIsAGap() throws {
        try save("m", "onions", 34000)
        XCTAssertEqual(try read("onions", "carrots")["missing"].map { $0["item_key"] }, ["carrots"])
        XCTAssertTrue(try read("carrots").totals.isEmpty)
    }

    func testRetryAfterReopenKeepsOriginalClock() throws {
        let body = "🥛 Café 300"
        try receive("m", body)
        try reopen()
        try receive("m", body, clock: 999)
        XCTAssertEqual(try read()["unprocessed"].count, 1)
        XCTAssertEqual(try db.run("SELECT body, received_ms FROM messages"), [["body": body, "received_ms": "123"]])
        rejected { try receive("m", body + "0") }
        rejected { try receive("m", body, thread: "b") }
        try receive("new", body)
        XCTAssertEqual(try read()["unprocessed"].count, 2)
    }

    func testPartialMessageReplyAndReviewScope() throws {
        try receive("m", "Paid 200 for milk and bought bread too")
        try db.transaction {
            try decide(stage("m", "milk"), "m", "milk", 20000)
            try stage("m", "bread", part: 1)
            try seal("m")
        }
        XCTAssertTrue(try read("milk")["pending"].isEmpty)
        XCTAssertEqual(try read()["pending"].count, 1)
        XCTAssertEqual(try read().totals, ["EUR": 20000])
        XCTAssertTrue(try read(start: march)["pending"].isEmpty)
        try receive("reply", "Bread was 100", reply: "m/1")
        try db.transaction {
            try decide("m/1", "reply", "bread", 10000)
            try seal("reply")
        }
        try reopen()
        let answer = try read()
        XCTAssertEqual(try answer.totals, ["EUR": 30000])
        XCTAssertEqual(answer.sources, ["m/0", "m/1"])
        XCTAssertEqual(try read("bread")["purchase"].first?["evidence_id"], "reply")
        XCTAssertTrue(answer["pending"].isEmpty && answer["unprocessed"].isEmpty)
        rejected { try decide("m/1", "reply", "bread", 10000) }
        XCTAssertEqual(try read().totals, ["EUR": 30000])
    }

    func testRollbackLeavesCapture() throws {
        try receive("m", "milk and bread")
        rejected {
            try decide(stage("m", "milk"), "m", "milk", 20000)
            try decide(stage("m", "bread", part: 1), "m", "bread", -10)
            try seal("m")
        }
        let answer = try read()
        XCTAssertTrue(answer["purchase"].isEmpty && answer["pending"].isEmpty)
        XCTAssertEqual(answer["unprocessed"].count, 1)
    }

    func testOtherChatAndLateAnswerCannotReviveCancellation() throws {
        try receive("m", "Two cartons for 300")
        try db.transaction {
            try stage("m", "cartons")
            try seal("m")
        }
        try receive("x", "Each", thread: "b", reply: "m/0")
        rejected { try decide("m/0", "x", "cartons", 60000) }
        try receive("cancel", "Cancel", reply: "m/0")
        try db.transaction {
            try decide("m/0", "cancel", action: "discard")
            try seal("cancel")
        }
        try receive("late", "Each", reply: "m/0")
        rejected { try decide("m/0", "late", "cartons", 60000) }
        XCTAssertTrue(try read().totals.isEmpty)
        XCTAssertTrue(try read()["pending"].isEmpty)
    }

    func testResolveRevisionsBeforeFiltering() throws {
        try save("a", "onions", 34000)
        let first = try save("b", "carrots", 28000)
        let cutoff = try XCTUnwrap(read()["snapshot"].first?["revision"].flatMap(Int64.init))
        let correction = try save("c", "carrots", 25000, target: first)
        XCTAssertEqual(try read().totals, ["EUR": 59000])
        XCTAssertEqual(try read(through: cutoff).totals, ["EUR": 62000])
        let moved = try save("d", "beans", 25000, day: march, target: correction)
        XCTAssertEqual(try read(end: march).totals, ["EUR": 34000])
        XCTAssertEqual(try read(start: march).totals, ["EUR": 25000])
        XCTAssertTrue(try read("carrots").sources.isEmpty)
        try receive("undo", "Undo beans")
        try db.transaction {
            let key = try stage("undo", "beans", target: moved)
            try decide(key, "undo", action: "void", target: moved)
            try seal("undo")
        }
        XCTAssertEqual(try read().totals, ["EUR": 34000])
        XCTAssertEqual(try read(through: cutoff).sources, ["a/0", "b/0"])
    }

    func testHistoryIncludesClarificationAndOriginal() throws {
        try receive("m", "I bought bread")
        try db.transaction {
            try stage("m", "bread")
            try seal("m")
        }
        try receive("r", "200", reply: "m/0")
        let original = try db.transaction {
            let seq = try decide("m/0", "r", "bread", 20000)
            try seal("r")
            return seq
        }
        let edit = try save("edit", "bread", 15000, target: original)
        let history = try db.run("history.sql", ["revision": edit])
        XCTAssertEqual(history.map { $0["amount_minor"] }, ["15000", "20000"])
        XCTAssertEqual(history.last?["original_text"], "I bought bread")
        XCTAssertEqual(history.last?["evidence_text"], "200")
        let frozen = try db.run("history.sql", ["revision": original])
        XCTAssertEqual(frozen.map { $0["seq"] }, [String(original)])
    }

    func testCompetingEditsAndBothSidesOfPendingScope() throws {
        let original = try save("m", "carrots", 28000)
        try receive("edit", "It was beans in March")
        try db.transaction {
            try stage("edit", "beans", day: march, target: original)
            try seal("edit")
        }
        XCTAssertEqual(try read("carrots", end: march)["pending"].count, 1)
        XCTAssertEqual(try read("beans", start: march)["pending"].count, 1)
        XCTAssertTrue(try read("beans", end: march)["pending"].isEmpty)
        try save("winner", "carrots", 25000, target: original)
        try receive("approve", "Yes", reply: "edit/0")
        rejected { try decide("edit/0", "approve", "beans", 28000) }
        rejected { try decide("edit/0", "approve", "beans", 28000, target: original) }
        XCTAssertEqual(try read().totals, ["EUR": 25000])
    }

    func testSealedQuestionAndImmutableHistory() throws {
        try receive("q", "How much did I pay?")
        try seal("q")
        XCTAssertTrue(try read()["unprocessed"].isEmpty)
        rejected { try stage("q", "milk") }
        try save("m", "milk", 300)
        for table in ["messages", "processed", "proposals", "decisions"] {
            rejected { try db.script("DELETE FROM \(table)") }
        }
        rejected { try db.script("UPDATE decisions SET amount_minor = 1") }
    }

    func testLiveSnapshotWithConcurrentWriter() throws {
        try save("a", "onions", 34000)
        try receive("b", "Carrots")
        try db.transaction {
            try stage("b", "carrots")
            try seal("b")
        }
        let reader = try ReferenceDB(url)
        try reader.transaction {
            let before = try read(reader: reader)
            try receive("c", "280", reply: "b/0")
            try db.transaction {
                try decide("b/0", "c", "carrots", 28000)
                try seal("c")
            }
            let same = try read(reader: reader)
            XCTAssertEqual(try same.totals, try before.totals)
            XCTAssertEqual(try same.totals, ["EUR": 34000])
            XCTAssertEqual(same["pending"].count, 1)
        }
        XCTAssertEqual(try read(reader: reader).totals, ["EUR": 62000])
        XCTAssertTrue(try read(reader: reader)["pending"].isEmpty)
    }

    func testSourceAndReplyMustFinishInTheirTransactions() throws {
        try receive("m", "milk")
        rejected { try decide(stage("m", "milk"), "m", "milk", 20000) }
        XCTAssertEqual(try read()["unprocessed"].count, 1)
        XCTAssertTrue(try read().sources.isEmpty)
        try db.transaction {
            try stage("m", "milk")
            try seal("m")
        }
        try receive("answer", "200", reply: "m/0")
        rejected { try decide("m/0", "answer", "milk", 20000) }
        XCTAssertEqual(try read()["pending"].count, 1)
        XCTAssertEqual(try read()["unprocessed"].count, 1)
    }

    func testSameThreadReplyMustMatchItsCard() throws {
        try receive("m", "milk and bread")
        try db.transaction {
            try stage("m", "milk")
            try stage("m", "bread", part: 1)
            try seal("m")
        }
        try receive("answer", "100", reply: "m/1")
        rejected { try decide("m/0", "answer", "milk", 10000) }
        rejected { try stage("answer", "bread") }
        try db.transaction {
            try decide("m/1", "answer", "bread", 10000)
            try seal("answer")
        }
        XCTAssertEqual(try read().sources, ["m/1"])
        XCTAssertEqual(try read()["pending"].count, 1)
    }

    func testInvalidMoneyAndDates() throws {
        let cases: [(String, String, Any)] = [
            ("EUR\0extra", february, 1000), ("eur", february, 1000),
            ("EUR", "2026-02-30", 1000), ("EUR", "2026-2-1", 1000),
            ("EUR", february, 0), ("EUR", february, 1.1)
        ]
        for (index, entry) in cases.enumerated() {
            let (code, day, amount) = entry
            let id = String(index)
            try receive(id, "Milk")
            rejected {
                let key = try stage(id, "milk", day: day)
                try decide(key, id, "milk", amount, day: day, currency: code)
                try seal(id)
            }
        }
        XCTAssertTrue(try read().totals.isEmpty)
    }

    func testTenThousandSourcesAcrossThirtyOneThreads() throws {
        var expected: [String: Row] = [:]
        var totals: [String: Int64] = [:]
        try db.transaction {
            for i in 0..<10000 {
                let item = ["milk", "milk powder", "coffee", "tea", "iced tea"][i % 5]
                let day = String(format: "2026-02-%02d", i % 28 + 1)
                let currency = i % 11 == 0 ? "USD" : "EUR"
                let minor = 100 * (i % 23 + 1)
                let id = "m\(i)"
                try receive(id, "\(item) \(minor) minor units", thread: String(i % 31), clock: i)
                let key = try stage(id, item, day: day)
                try decide(key, id, item, minor, day: day, currency: currency)
                try seal(id)
                if ["milk", "tea"].contains(item), (9...11).contains(i % 28 + 1) {
                    expected[id] = ["item_key": item, "currency": currency, "amount_minor": String(minor)]
                    totals[currency, default: 0] += Int64(minor)
                }
            }
        }
        try reopen()
        let answer = try read("milk", "tea", start: "2026-02-09", end: "2026-02-12")
        XCTAssertEqual(try answer.totals, totals)
        XCTAssertEqual(answer["purchase"].count, expected.count)
        for row in answer["purchase"] {
            let id = try XCTUnwrap(row["message_id"])
            let values = try XCTUnwrap(expected.removeValue(forKey: id))
            for (key, value) in values { XCTAssertEqual(row[key], value, id) }
        }
        XCTAssertTrue(expected.isEmpty)
        for kind in ["pending", "unprocessed", "missing"] { XCTAssertTrue(answer[kind].isEmpty) }
    }

    func testCurrencySeparationAndOverflow() throws {
        try save("p", "milk", 20000)
        try save("u", "milk", 150, currency: "USD")
        XCTAssertEqual(try read().totals, ["EUR": 20000, "USD": 150])
        try save("large", "milk", Int64.max)
        XCTAssertThrowsError(try read()) { error in
            XCTAssertTrue((error as? SQLiteFailure)?.message.contains("overflow") == true)
        }
    }
}
#endif
