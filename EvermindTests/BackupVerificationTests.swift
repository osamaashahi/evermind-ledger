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

    func testRecoveryKeyAcceptsPastedRepresentationsOfTheSameBytes() {
        let sample = Data([0xfb, 0xff] + Array(repeating: UInt8(0x33), count: 30))
        let base64 = sample.base64EncodedString()
        XCTAssertTrue(base64.hasPrefix("+/"))
        let urlSafe = base64.replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        let wrapped = "\u{FEFF}\u{200E}\(base64.prefix(16))\t\n\u{00A0}\u{200B}" +
            "\(base64.dropFirst(16))\u{200F}\u{202F} "
        for input in [base64, String(base64.dropLast()), urlSafe, String(urlSafe.dropLast()), wrapped] {
            XCTAssertEqual(RecoveryKeyInput(input).bytes, sample)
        }
    }

    func testRecoveryKeyRejectsMalformedInputEvenIfTheDecoderWouldIgnoreIt() {
        let padded = Data(repeating: 0, count: 32).base64EncodedString()
        // The low two bits of the final symbol are unused. Only zero is canonical.
        let noncanonical = String(padded.dropLast(2)) + "B"
        for input in [
            "", " \n", String(padded.dropLast(2)), padded + "=", padded + "==",
            Data(repeating: 0, count: 31).base64EncodedString(),
            Data(repeating: 0, count: 33).base64EncodedString(),
            noncanonical, noncanonical + "=", "!\(padded.dropFirst())",
            "\(padded.prefix(12))=\(padded.dropFirst(13))",
            "Recovery key " + padded, "\(padded.prefix(8)) key \(padded.dropFirst(8))"
        ] {
            XCTAssertNil(RecoveryKeyInput(input).bytes)
        }
    }

    func testVerificationOnlyAppliesToTheExportedFile() throws {
        let suite = "BackupVerificationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Data([0x0a, 0x03, 0xf4, 0xcd]) + Data(repeating: 0, count: 28)
        var other = first
        other[31] = 1
        let status = JournalBackupStatus.recordExport(fileID: first, defaults: defaults)
        XCTAssertEqual(status.reference, "0A03F4CD")
        XCTAssertTrue(status.matches(fileID: first))
        XCTAssertFalse(status.matches(fileID: other), "The displayed prefix alone must never prove a match.")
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
