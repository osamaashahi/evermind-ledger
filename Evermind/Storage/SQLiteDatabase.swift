#if canImport(SQLite3)
import Foundation
import SQLite3

enum LedgerError: LocalizedError {
    case unavailable, unsupported, damaged, conflict, currency, storage(Int32)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Storage is unavailable. Unlock the device and try again."
        case .unsupported: return "This database belongs to a different app or format."
        case .damaged: return "The ledger could not be verified. Keep the original file for recovery."
        case .conflict: return "This entry has changed. Review its current version before trying again."
        case .currency: return "Review the currency and the prices before saving."
        case .storage(let code) where code & 0xff == SQLITE_FULL:
            return "Storage is full. Free some space and retry."
        case .storage: return "The ledger could not complete this operation. Retry when storage is available."
        }
    }
}

enum SQLValue: Codable, Sendable {
    case text(String), integer(Int64), null
}

// Statements and their columns live only inside a synchronous operation on the store actor.
struct SQLRow {
    fileprivate let statement: OpaquePointer

    func archiveValues() throws -> [SQLValue] {
        try (0..<sqlite3_column_count(statement)).map { index in
            switch sqlite3_column_type(statement, index) {
            case SQLITE_INTEGER: return .integer(try integer(index))
            case SQLITE_TEXT: return .text(try text(index))
            case SQLITE_NULL: return .null
            default: throw LedgerError.damaged
            }
        }
    }

    func integer(_ index: Int32) throws -> Int64 {
        guard sqlite3_column_type(statement, index) == SQLITE_INTEGER else { throw LedgerError.damaged }
        return sqlite3_column_int64(statement, index)
    }

    func text(_ index: Int32) throws -> String {
        guard sqlite3_column_type(statement, index) == SQLITE_TEXT,
              let bytes = sqlite3_column_text(statement, index) else { throw LedgerError.damaged }
        let buffer = UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, index)))
        guard let result = String(bytes: buffer, encoding: .utf8) else { throw LedgerError.damaged }
        return result
    }

    func optionalText(_ index: Int32) throws -> String? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        return try text(index)
    }

    func id(_ index: Int32) throws -> UUID {
        guard let id = UUID(uuidString: try text(index)) else { throw LedgerError.damaged }
        return id
    }
}

final class SQLiteDatabase {
    private var handle: OpaquePointer?

    private convenience init(_ url: URL) throws {
        var flags = SQLITE_OPEN_READWRITE
        #if os(iOS) && !targetEnvironment(simulator)
        flags |= SQLITE_OPEN_FILEPROTECTION_COMPLETE
        #endif
        try self.init(path: url.path, flags: flags)
    }

    private init(path: String, flags: Int32) throws {
        var db: OpaquePointer?
        let result = sqlite3_open_v2(path, &db, flags, nil)
        guard result == SQLITE_OK, let db else {
            sqlite3_close_v2(db)
            throw LedgerError.storage(result)
        }
        handle = db
        sqlite3_busy_timeout(db, 2_000)
    }

    /// Exercise the real schema, constraints and migrations without opening
    /// the live journal or creating a plaintext file during verification.
    static func verificationDatabase() throws -> SQLiteDatabase {
        let db = try SQLiteDatabase(path: ":memory:", flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_MEMORY)
        try db.script("PRAGMA temp_store=MEMORY; PRAGMA foreign_keys=ON; PRAGMA recursive_triggers=ON;")
        guard try db.integer("PRAGMA foreign_keys") == 1, try db.integer("PRAGMA temp_store") == 2
        else { throw LedgerError.unavailable }
        try db.transaction { try db.script(LedgerSchema.v1) }
        try LedgerSchema.upgrade(db, migrations: LedgerSchema.migrations)
        return db
    }

    deinit { close() }

    var inTransaction: Bool {
        guard let handle else { return false }
        return sqlite3_get_autocommit(handle) == 0
    }

    func close() {
        if let handle {
            sqlite3_close_v2(handle)
            self.handle = nil
        }
    }

    // Only change directory attributes on a dedicated, app-owned directory.
    static func prepareDirectory(_ directory: URL) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try protect(directory, type: .typeDirectory)
        } catch {
            throw LedgerError.unavailable
        }
    }

    // Create a pristine database beside the final destination so an interrupted first launch can retry.
    static func open(at url: URL, migrations: [LedgerSchema.Migration] = LedgerSchema.migrations,
                     beforeCommit: (() throws -> Void)? = nil) throws -> SQLiteDatabase {
        guard url.isFileURL, sqlite3_libversion_number() >= 3_038_000 else { throw LedgerError.unsupported }
        do {
            let files = FileManager.default
            let directory = url.deletingLastPathComponent()
            if !files.fileExists(atPath: directory.path) {
                try prepareDirectory(directory)
            }
            if !files.fileExists(atPath: url.path) {
                for suffix in ["-wal", "-shm", "-journal"] {
                    guard !files.fileExists(atPath: url.path + suffix) else { throw LedgerError.damaged }
                }
                let staging = directory.appendingPathComponent(UUID().uuidString + ".sqlite")
                try Data().write(to: staging, options: .withoutOverwriting)
                defer {
                    try? files.removeItem(at: staging)
                    try? files.removeItem(at: URL(fileURLWithPath: staging.path + "-journal"))
                }
                try protect(staging, type: .typeRegular)
                do {
                    let fresh = try SQLiteDatabase(staging)
                    defer { fresh.close() }
                    try fresh.transaction { try fresh.script(LedgerSchema.v1) }
                }
                try files.moveItem(at: staging, to: url)
            }

            // The app ID is written before the first switch to WAL and never changes.
            // Refuse a foreign file without asking SQLite to open or recover its journal.
            let input = try FileHandle(forReadingFrom: url)
            let header = try input.read(upToCount: 100) ?? Data()
            try input.close()
            guard header.count == 100,
                  header[68..<72].reduce(Int64(0), { ($0 << 8) | Int64($1) }) == LedgerSchema.applicationID
            else { throw LedgerError.unsupported }

            try protectFiles(at: url, requireSidecars: false)
            let db = try SQLiteDatabase(url)
            let latest = migrations.last?.version ?? 1
            try db.script("""
                PRAGMA foreign_keys = ON;
                PRAGMA recursive_triggers = ON;
                PRAGMA temp_store = MEMORY;
                PRAGMA secure_delete = ON;
                PRAGMA synchronous = FULL;
                """)
            let current = try LedgerSchema.validate(db, latest: latest)
            guard try db.integer("PRAGMA foreign_keys") == 1,
                  try db.integer("PRAGMA recursive_triggers") == 1,
                  try db.integer("PRAGMA temp_store") == 2,
                  try db.integer("PRAGMA secure_delete") == 1,
                  try db.strings("PRAGMA journal_mode = WAL") == ["wal"],
                  try db.integer("PRAGMA synchronous") == 2
            else { throw LedgerError.unavailable }
            try db.script("BEGIN IMMEDIATE; ROLLBACK;")
            try protectFiles(at: url, requireSidecars: true)
            if current < latest {
                try LedgerSchema.upgrade(db, migrations: migrations, beforeCommit: beforeCommit)
            }
            return db
        } catch let error as LedgerError {
            throw error
        } catch {
            // Foundation errors may contain the absolute database path.
            throw LedgerError.unavailable
        }
    }

    private static func protectFiles(at url: URL, requireSidecars: Bool) throws {
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let file = URL(fileURLWithPath: url.path + suffix)
            if !FileManager.default.fileExists(atPath: file.path) {
                if suffix == "-journal" || (!requireSidecars && !suffix.isEmpty) { continue }
                throw LedgerError.unavailable
            }
            try protect(file, type: .typeRegular)
        }
    }

    private static func protect(_ url: URL, type: FileAttributeType) throws {
        let files = FileManager.default
        guard try files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == type
        else { throw LedgerError.unavailable }
        #if os(iOS) && !targetEnvironment(simulator)
        try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        var location = url
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try location.setResourceValues(flags)
        location.removeAllCachedResourceValues()
        guard try files.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType == .complete,
              try location.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
        else { throw LedgerError.unavailable }
        #endif
    }

    func transaction<T>(write: Bool = true, _ body: () throws -> T) throws -> T {
        try script(write ? "BEGIN IMMEDIATE" : "BEGIN DEFERRED")
        do {
            let value = try body()
            try script("COMMIT")
            return value
        } catch {
            try? script("ROLLBACK")
            // An uncertain connection must never service another request with
            // uncommitted data or suspended guards still visible.
            if inTransaction { close() }
            throw error
        }
    }

    // Use only for fixed schema, migration and connection instructions.
    func script(_ sql: String) throws {
        guard let handle else { throw LedgerError.unavailable }
        let result = sqlite3_exec(handle, sql, nil, nil, nil)
        guard result == SQLITE_OK else { throw LedgerError.storage(result) }
    }

    @discardableResult
    func insert(_ sql: String, _ arguments: [SQLValue]) throws -> Int64 {
        guard let handle else { throw LedgerError.unavailable }
        try execute(sql, arguments)
        return sqlite3_last_insert_rowid(handle)
    }

    func execute(_ sql: String, _ arguments: [SQLValue]) throws {
        _ = try rows(sql, arguments) { _ -> Void in throw LedgerError.damaged }
    }

    func integer(_ sql: String) throws -> Int64 {
        let result = try rows(sql) { try $0.integer(0) }
        guard let value = result.first, result.count == 1 else { throw LedgerError.damaged }
        return value
    }

    func strings(_ sql: String) throws -> [String] {
        try rows(sql) { try $0.text(0) }
    }

    func rows<T>(_ sql: String, _ arguments: [SQLValue] = [], read: (SQLRow) throws -> T) throws -> [T] {
        guard let handle else { throw LedgerError.unavailable }
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard result == SQLITE_OK, let statement else { throw LedgerError.storage(result) }
        defer { sqlite3_finalize(statement) }
        guard Int(sqlite3_bind_parameter_count(statement)) == arguments.count else { throw LedgerError.damaged }
        for (offset, argument) in arguments.enumerated() {
            let index = Int32(offset + 1)
            let status: Int32
            switch argument {
            case .integer(let n):
                status = sqlite3_bind_int64(statement, index, n)
            case .text(let value):
                guard let length = Int32(exactly: value.utf8.count) else { throw LedgerError.damaged }
                status = sqlite3_bind_text(statement, index, value, length,
                                           unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .null:
                status = sqlite3_bind_null(statement, index)
            }
            guard status == SQLITE_OK else { throw LedgerError.storage(status) }
        }
        var values: [T] = []
        while true {
            let status = sqlite3_step(statement)
            switch status {
            case SQLITE_ROW: values.append(try read(SQLRow(statement: statement)))
            case SQLITE_DONE: return values
            default: throw LedgerError.storage(status)
            }
        }
    }
}
#endif
