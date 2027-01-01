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
        guard let result else { throw JournalFileError.invalid }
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
        guard !data.isEmpty else { throw JournalFileError.invalid }
        guard data.count <= JournalBackup.maximumFileSize else { throw JournalFileError.tooLarge }
        return data
    }
}
