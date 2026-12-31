import SwiftUI
import UniformTypeIdentifiers

private struct JournalDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .commaSeparatedText] }
    let bytes: Data

    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw JournalFileError.invalid }
        bytes = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct JournalDataView: View {
    let ledger: LedgerSession
    @State private var backup: JournalBackup?
    @State private var recordedKey = false
    @State private var document: JournalDocument?
    @State private var exporting = false
    @State private var csv = false
    @State private var importing = false
    @State private var selectedFile: Data?
    @State private var key = ""
    @State private var busy = false
    @State private var erasing = false
    @State private var confirmation = ""
    @State private var notice: String?

    var body: some View {
        List {
            backupSection
            restoreSection
            Section {
                Button("Export expenses as CSV") {
                    guard let snapshot = ledger.snapshot else { return }
                    export(snapshot.purchasesCSV(), asCSV: true)
                }
                .accessibilityIdentifier("exportCSV")
                .disabled(ledger.snapshot?.purchases.isEmpty != false)
            } footer: {
                Text("Unencrypted. Includes current expenses only, without pending entries, chats or history. A CSV cannot restore a journal.")
            }
            .ledgerRows()
            Section {
                Button("Erase journal…", role: .destructive) {
                    confirmation = ""
                    erasing = true
                }
                .accessibilityIdentifier("eraseJournal")
            } footer: {
                Text("Removes all journal data from this iPhone. Files you already exported remain wherever you saved them.")
            }
            .ledgerRows()
        }
        .ledgerList("Journal data")
        .disabled(busy || ledger.isBusy)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .interactiveDismissDisabled(busy)
        .navigationBarBackButtonHidden(busy)
        .fileExporter(isPresented: $exporting, document: document,
                      contentType: csv ? .commaSeparatedText : .data,
                      defaultFilename: csv ? "Sumrise-expenses.csv" : "Sumrise-\(PurchaseDay.key(.now)).sumrise") { result in
            document = nil
            switch result {
            case .success:
                notice = csv ? "Expenses exported." : "Backup saved. Keep its recovery key separately."
            case .failure: notice = "Couldn’t save the file. Check the destination and try again."
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else {
                notice = "Couldn’t open the selected file."
                return
            }
            run {
                let file = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let input = try FileHandle(forReadingFrom: url)
                    defer { try? input.close() }
                    var data = Data()
                    while data.count <= JournalBackup.maximumFileSize,
                          let chunk = try input.read(upToCount: 65536), !chunk.isEmpty {
                        data.append(chunk)
                    }
                    guard data.count <= JournalBackup.maximumFileSize else { throw JournalFileError.tooLarge }
                    return data
                }.value
                key = ""
                selectedFile = file
            }
        }
        .alert("Erase this journal?", isPresented: $erasing) {
            TextField("Type ERASE", text: $confirmation)
                .autocorrectionDisabled().textInputAutocapitalization(.characters)
            Button("Cancel", role: .cancel) {}
            Button("Erase permanently", role: .destructive) {
                guard confirmation == "ERASE" else { return }
                run { try await ledger.replaceJournal(.erase) }
            }
            .disabled(confirmation != "ERASE")
        } message: {
            Text("This deletes all expenses, edits, chats, pending items, drafts and saved answers. You can only recover data from a separate backup. Type ERASE to confirm.")
        }
        .alert("Journal data", isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }

    private var backupSection: some View {
        Section {
            if let backup {
                Text("Save this key separately in your password manager. You’ll need it to open this backup. Sumrise cannot recover it after you leave this screen.")
                Text(verbatim: backup.key)
                    .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .privacySensitive().accessibilityIdentifier("backupKey")
                Toggle("I saved the recovery key", isOn: $recordedKey)
                Button("Save encrypted backup") { export(backup.file, asCSV: false) }
                    .disabled(!recordedKey)
                Button("Clear key and finish") {
                    self.backup = nil
                    recordedKey = false
                    document = nil
                }
            } else {
                Button("Create encrypted backup") {
                    run { backup = try await ledger.backup() }
                }
                .accessibilityIdentifier("createBackup")
            }
        } header: {
            Text("Backup").ledgerSectionLabel()
        } footer: {
            Text("Includes expenses, currency, pending entries, conversations and edit history. Unsent text and appearance settings stay out of the backup.")
        }
        .ledgerRows()
    }

    private var restoreSection: some View {
        Section {
            Button(selectedFile == nil ? "Choose backup…" : "Choose another backup…") {
                importing = true
            }
            .accessibilityIdentifier("chooseBackup")
            if let file = selectedFile {
                SecureField("Recovery key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                Button("Restore journal") {
                    let secret = key
                    let session = ledger.generation
                    run {
                        let archive = try await Task.detached(priority: .userInitiated) {
                            try JournalBackup.open(file: file, key: secret)
                        }.value
                        guard ledger.generation == session else { return }
                        try await ledger.replaceJournal(.restore(archive))
                    }
                }
                .disabled(key.isEmpty)
            }
        } header: {
            Text("Restore").ledgerSectionLabel()
        } footer: {
            Text("Use a trusted Sumrise backup with its matching key on an empty journal. Restoring clears unsent text. Existing journal history prevents a restore.")
        }
        .ledgerRows()
    }

    private func export(_ data: Data, asCSV: Bool) {
        csv = asCSV
        document = JournalDocument(data)
        exporting = true
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        let session = ledger.generation
        Task { @MainActor in
            defer { busy = false }
            guard session == ledger.generation else { return }
            do { try await action() }
            catch let error as JournalFileError { notice = error.localizedDescription }
            catch let error as LedgerError { notice = error.localizedDescription }
            catch { notice = "Couldn’t complete this operation. Check the file and available storage." }
        }
    }
}
