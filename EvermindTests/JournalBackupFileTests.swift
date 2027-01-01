#if os(iOS) && !SWIFT_PACKAGE
import Foundation
import XCTest
@testable import Evermind

private struct JournalBackupFile: Sendable {
    let name: String
    let bytes: Data
    let fileID: Data

    var reference: String { JournalBackupStatus.reference(for: fileID) }

    func matches(_ export: JournalBackup) -> Bool { export.fileID == fileID }

    init(reading url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            result = Result { try Self.readBytes(file) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw JournalFileError.fileFormat }
        name = url.lastPathComponent
        bytes = try result.get()
        fileID = JournalBackup.identifier(for: bytes)
    }

    private static func readBytes(_ url: URL) throws -> Data {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var data = Data()
        while data.count <= JournalBackup.maximumFileSize,
              let chunk = try input.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
        }
        guard !data.isEmpty else { throw JournalFileError.fileFormat }
        guard data.count <= JournalBackup.maximumFileSize else { throw JournalFileError.tooLarge }
        return data
    }
}

final class JournalBackupFileTests: XCTestCase {
    func testBackupTypeIsNotRegistered() {
        let types = Bundle.main.infoDictionary?["UTExportedTypeDeclarations"] as? [[String: Any]] ?? []
        XCTAssertFalse(types.contains { $0["UTTypeIdentifier"] as? String == "com.osamaashahi.sumrise.backup" })
    }

    func testBackupImportDistinguishesFileFormatKeyAndAuthentication() async throws {
        let journal = try LedgerStore()
        let backup = try await journal.backup()
        let other = try await journal.backup()
        let data = try JournalBackup.open(file: backup.file, key: backup.key)
        let pasted = "\u{feff}\n" + String(backup.key.dropLast()) + "\u{200b} "
        XCTAssertEqual(try JournalBackup.open(file: backup.file, key: pasted), data)
        XCTAssertThrowsError(try JournalBackup.open(file: Data("not a backup".utf8), key: backup.key)) {
            guard case JournalFileError.fileFormat = $0 else { return XCTFail("Expected a file format error") }
        }
        XCTAssertThrowsError(try JournalBackup.open(file: backup.file, key: "incomplete")) {
            guard case JournalFileError.keyFormat = $0 else { return XCTFail("Expected an incomplete key error") }
        }
        XCTAssertThrowsError(try JournalBackup.open(file: backup.file, key: other.key)) {
            guard case JournalFileError.keyOrFile = $0 else { return XCTFail("Expected authentication to fail") }
        }
        await journal.close()
    }

    func testReselectAndVerifySavedFileWithoutChangingAnExistingJournal() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = try LedgerStore(url: folder.appendingPathComponent("sample.sqlite"))
        let input = ChatInput(text: "Tea 5, Bread ?", day: "2026-01-01",
                              format: AmountFormat(locale: Locale(identifier: "en_US")))
        _ = try await journal.send(input)
        let original = try await journal.confirmCurrency(LedgerCurrency(code: "USD", scale: 2))
        let backup = try await journal.backup()
        let different = try await journal.backup()
        for name in ["Sumrise-test.sumrise", "Old backup"] {
            let url = folder.appendingPathComponent(name)
            try backup.file.write(to: url)
            let first = try JournalBackupFile(reading: url)
            XCTAssertEqual(first.name, name)
            XCTAssertTrue(first.matches(backup))
            XCTAssertFalse(first.matches(different))
            XCTAssertThrowsError(try JournalBackup.open(file: first.bytes, key: different.key))
            let second = try JournalBackupFile(reading: url)
            let plain = try JournalBackup.open(file: second.bytes, key: backup.key)
            let summary = try await LedgerStore.verifyArchive(plain)
            XCTAssertEqual(summary, BackupSummary(expenses: 1, pending: 1))
        }
        let snapshot = try await journal.snapshot()
        let state = try await journal.restoreEligibility()
        XCTAssertEqual(snapshot, original)
        XCTAssertEqual(state, .history)
        await journal.close()
    }
}
#endif
