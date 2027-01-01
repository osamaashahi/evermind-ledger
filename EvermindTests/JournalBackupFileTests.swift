#if os(iOS) && !SWIFT_PACKAGE
import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import Evermind

final class JournalBackupFileTests: XCTestCase {
    func testFilesRegistrationAndGenericDataFallback() throws {
        let type = JournalBackupFile.type
        XCTAssertEqual(type.preferredFilenameExtension, "sumrise")
        XCTAssertTrue(type.conforms(to: .data))
        XCTAssertTrue(JournalBackupFile.readableTypes.contains(.data))
        let types = try XCTUnwrap(Bundle.main.infoDictionary?["UTExportedTypeDeclarations"] as? [[String: Any]])
        XCTAssertTrue(types.contains { $0["UTTypeIdentifier"] as? String == type.identifier })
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
