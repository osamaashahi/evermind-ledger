import Foundation

extension LedgerSnapshot {
    /// Spreadsheet view of current posted spending only. No chat text or history.
    func purchasesCSV() -> Data {
        func quote(_ text: String) -> String {
            let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first
            let prefix = first.map { "=+-@".contains($0) } == true ? "'" : ""
            return "\"" + prefix + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func amount(_ purchase: Purchase) -> String {
            let scale = purchase.currency.scale
            let digits = String(purchase.amountMinor)
            guard scale > 0 else { return digits }
            let padded = String(repeating: "0", count: max(0, scale + 1 - digits.count)) + digits
            return String(padded.dropLast(scale)) + "." + String(padded.suffix(scale))
        }
        var csv = "Date,Item,Quantity,Shop,Variety,Currency,Amount,Category\r\n"
        for row in purchases {
            csv += [row.paidDay, quote(row.item), quote(row.quantity ?? ""), quote(row.shop ?? ""),
                    quote(row.variety ?? ""), row.currency.code, amount(row), row.category.title]
                .joined(separator: ",") + "\r\n"
        }
        return Data(csv.utf8)
    }
}

/// Only metadata about the latest encrypted export on this device. A successful
/// check of another file must never mark the latest export as verified.
struct JournalBackupStatus: Codable, Equatable {
    private static let key = "sumrise.lastEncryptedBackup"
    private let fileID: Data
    let exportedAt: Date
    private(set) var verifiedAt: Date?

    static func current(defaults: UserDefaults = .standard) -> Self? {
        guard let bytes = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }

    static func recordExport(fileID: Data, defaults: UserDefaults = .standard) -> Self {
        let status = Self(fileID: fileID, exportedAt: Date())
        defaults.set(try? JSONEncoder().encode(status), forKey: key)
        return status
    }

    @discardableResult
    static func recordVerification(fileID: Data, defaults: UserDefaults = .standard) -> Bool {
        guard var status = current(defaults: defaults), status.fileID == fileID else { return false }
        status.verifiedAt = Date()
        defaults.set(try? JSONEncoder().encode(status), forKey: key)
        return true
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

#if canImport(CryptoKit)
import CryptoKit

/// The random key goes to the owner separately, never into the file or preferences.
struct JournalBackup: Sendable {
    private static let header = Data("Sumrise-v1\n".utf8)
    static let maximumFileSize = JournalArchive.maximumSize + header.count + 28
    let key: String
    let file: Data
    let fileID: Data

    static func identifier(for file: Data) -> Data {
        Data(SHA256.hash(data: file))
    }

    init(archive: Data) throws {
        guard archive.count <= JournalArchive.maximumSize else { throw JournalFileError.tooLarge }
        let secret = SymmetricKey(size: .bits256)
        let box = try AES.GCM.seal(archive, using: secret, authenticating: Self.header)
        guard let bytes = box.combined else { throw JournalFileError.invalid }
        file = Self.header + bytes
        fileID = Self.identifier(for: file)
        key = secret.withUnsafeBytes { Data($0).base64EncodedString() }
    }

    static func open(file: Data, key: String) throws -> Data {
        guard file.count <= maximumFileSize else { throw JournalFileError.tooLarge }
        let compact = key.filter { !$0.isWhitespace }
        guard file.starts(with: header), let secret = Data(base64Encoded: compact), secret.count == 32,
              let box = try? AES.GCM.SealedBox(combined: Data(file.dropFirst(header.count))),
              let data = try? AES.GCM.open(box, using: SymmetricKey(data: secret), authenticating: header)
        else { throw JournalFileError.invalid }
        return data
    }
}

extension LedgerStore {
    func backup() throws -> JournalBackup {
        try JournalBackup(archive: archive())
    }
}
#endif
