#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class BackupVerificationTests: XCTestCase {
    private func store() throws -> LedgerStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return try LedgerStore(url: folder.appendingPathComponent("ledger.sqlite"))
    }

    private func pricedJournal() async throws -> LedgerStore {
        let source = try store()
        let input = ChatInput(text: "Tea 5, Bread ?", day: "2026-01-01", format: AmountFormat(locale: Locale(identifier: "en_US")))
        _ = try await source.send(input)
        _ = try await source.confirmCurrency(LedgerCurrency(code: "USD", scale: 2))
        return source
    }

    func testIsolatedCheckValidatesContentsAndDoesNotChangeJournal() async throws {
        let source = try await pricedJournal()
        let original = try await source.snapshot()
        let data = try await source.archive()
        let summary = try await LedgerStore.verifyArchive(data)
        XCTAssertEqual(summary, BackupSummary(expenses: 1, pending: 1))
        var broken = try JSONDecoder().decode(JournalArchive.self, from: data).rows
        broken["ledger_identity"] = []
        let invalid = try JSONEncoder().encode(JournalArchive(version: JournalArchive.schema, rows: broken))
        do {
            _ = try await LedgerStore.verifyArchive(invalid)
            XCTFail("A well-formed archive missing its ledger identity must fail the check.")
        } catch {}
        let after = try await source.snapshot()
        XCTAssertEqual(original, after)
    }

    func testEligibilityChecksCurrencyAfterAllVisibleEntriesWereDeleted() async throws {
        let target = try store()
        let eligibility = try await target.restoreEligibility()
        XCTAssertEqual(eligibility, .empty)
        let source = try await pricedJournal()
        let data = try await source.archive()
        let restored = try await target.restoreArchive(data)
        let populated = try await target.restoreEligibility()
        XCTAssertEqual(populated, .history)
        _ = try await target.eraseEntries(restored.purchases, pending: restored.waitingForPrice)
        let currencyOnly = try await target.restoreEligibility()
        XCTAssertEqual(currencyOnly, .currencyOnly)
        do {
            _ = try await target.restoreArchive(data)
            XCTFail("The UI check must not replace the transactional guard.")
        } catch JournalFileError.notEmpty {}
        _ = try await target.eraseJournal()
        let cleared = try await target.restoreEligibility()
        XCTAssertEqual(cleared, .empty)
    }

    func testVerificationOnlyAppliesToTheExportedFile() throws {
        let suite = "BackupVerificationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Data([1])
        let other = Data([2])
        let status = JournalBackupStatus.recordExport(fileID: first, defaults: defaults)
        XCTAssertNil(status.verifiedAt)
        XCTAssertFalse(JournalBackupStatus.recordVerification(fileID: other, defaults: defaults))
        XCTAssertEqual(JournalBackupStatus.current(defaults: defaults), status)
        XCTAssertTrue(JournalBackupStatus.recordVerification(fileID: first, defaults: defaults))
        XCTAssertNotNil(JournalBackupStatus.current(defaults: defaults)?.verifiedAt)
        _ = JournalBackupStatus.recordExport(fileID: other, defaults: defaults)
        XCTAssertNil(JournalBackupStatus.current(defaults: defaults)?.verifiedAt)
        JournalBackupStatus.clear(defaults: defaults)
        XCTAssertNil(JournalBackupStatus.current(defaults: defaults))
    }
}
#endif
