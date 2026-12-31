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
        var csv = "Date,Item,Quantity,Currency,Amount\r\n"
        for row in purchases {
            csv += [row.paidDay, quote(row.item), quote(row.quantity ?? ""), row.currency.code, amount(row)]
                .joined(separator: ",") + "\r\n"
        }
        return Data(csv.utf8)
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

    init(archive: Data) throws {
        guard archive.count <= JournalArchive.maximumSize else { throw JournalFileError.tooLarge }
        let secret = SymmetricKey(size: .bits256)
        let box = try AES.GCM.seal(archive, using: secret, authenticating: Self.header)
        guard let bytes = box.combined else { throw JournalFileError.invalid }
        file = Self.header + bytes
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
