import Foundation
import UniformTypeIdentifiers

/// Files may return a generic data type for an older, renamed or extensionless
/// backup. Neither its filename nor the type supplied by Files proves identity.
struct JournalBackupFile: Sendable {
    static let type = UTType(exportedAs: "com.osamaashahi.sumrise.backup", conformingTo: .data)
    static let readableTypes: [UTType] = [type, .data]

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
#if DEBUG && targetEnvironment(simulator)
extension JournalBackupFile {
    // A UI test can stand in for the external Files provider. Keep the same
    // encrypted file for repeated selections during this simulator launch.
    private static let fixture = Task.detached { () async throws -> (JournalBackupFile, String) in
        let store = try LedgerStore()
        _ = try await store.chooseInitialCurrency(LedgerCurrency(code: "USD", scale: 2))
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        for (offset, usage) in [-4: 67, -3: 78, -2: 65, -1: 45, 0: 100].sorted(by: { $0.key < $1.key }) {
            guard let date = calendar.date(byAdding: .month, value: offset, to: now) else {
                throw JournalFileError.fileFormat
            }
            let day = PurchaseDay.key(date)
            let entry = PurchaseDraft(id: UUID(), item: "Electricity", amount: String(usage * 10),
                                      format: format, paidDay: day, quantity: "\(usage) kWh")
            _ = try await store.submit(entry)
        }
        let backup = try await store.backup()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sumrise")
        try backup.file.write(to: url, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: url) }
        return (try JournalBackupFile(reading: url), backup.key)
    }

    static func testFixture() async throws -> (JournalBackupFile, String) {
        try await fixture.value
    }
}
#endif
