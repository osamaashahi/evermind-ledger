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
    @Environment(\.scenePhase) private var phase
    @State private var status = JournalBackupStatus.current()
    @State private var busy = false
    @State private var erasing = false
    @State private var confirmation = ""
    @State private var notice: String?

    var body: some View {
        List {
            backupSection
            BackupCheckSection(ledger: ledger, busy: $busy) {
                status = JournalBackupStatus.current()
            }
            Section {
                Button("Export expenses as CSV") {
                    guard let snapshot = ledger.snapshot else { return }
                    export(snapshot.purchasesCSV(), asCSV: true)
                }
                .accessibilityIdentifier("exportCSV")
                .disabled(ledger.snapshot?.purchases.isEmpty != false)
            } footer: {
                Text("Unencrypted. Includes current expenses only, without pending entries or history. A CSV cannot restore a journal.")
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
                if csv {
                    notice = "Expenses exported."
                } else if let backup {
                    status = JournalBackupStatus.recordExport(fileID: backup.fileID)
                    notice = "Backup exported. Choose the saved file and enter its key to verify it."
                }
            case .failure: notice = "Couldn’t save the file. Check the destination and try again."
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                erasing = false
                confirmation = ""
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
            Text("This deletes all expenses, edits, pending items, drafts and older records. You can only recover data from a separate backup. Type ERASE to confirm.")
        }
        .alert("Journal data", isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }

    private var backupSection: some View {
        Section {
            if let status {
                LabeledContent("Last export", value: status.exportedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Verified", value: status.verifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Not yet")
            }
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
            Text("This journal is excluded from iPhone backups. An encrypted export includes saved entries, pending items, original text, currencies and history. Keep the file and key separately.")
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

/// Available even if opening the device journal failed. No live store is
/// created here, and the user cannot replace an unreadable database.
struct JournalRecoveryHelp: View {
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Keep Sumrise installed. Deleting the app can remove the only copy of your journal.")
                    Text("Unlock your iPhone, check available storage and try opening Sumrise again. If needed, update the app.")
                    Text("You can check a saved backup here and restore it on an iPhone with an empty journal.")
                }
                .ledgerRows()
                BackupCheckSection(ledger: nil, busy: $busy) {}
            }
            .ledgerList("Recovery help")
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(busy)
                }
            }
        }
        .presentationBackground(Color.conversation)
    }
}

private struct BackupCheckSection: View {
    let ledger: LedgerSession?
    @Binding var busy: Bool
    let onVerified: () -> Void
    @State private var eligibility: RestoreEligibility?
    @State private var importing = false
    @State private var selectedFile: Data?
    @State private var key = ""
    @State private var summary: BackupSummary?
    @State private var restoreData: Data?
    @State private var problem: String?

    private var guidance: String {
        guard ledger != nil else { return "Verification leaves your journal untouched." }
        switch eligibility {
        case .empty: return "This journal is empty. Verify the backup before restoring. A restore clears unsent text."
        case .currencyOnly: return "This journal retains a saved currency. You can verify a backup here, but restoring requires an empty journal."
        case .history: return "This journal contains records or history. You can verify a backup here, but restoring requires an empty journal."
        case nil: return "Verification is available. Restore requires a confirmed empty journal."
        }
    }

    var body: some View {
        Section {
            Text(guidance).font(.footnote).foregroundStyle(Color.journalBody)
                .accessibilityIdentifier("restoreEligibility")
            Button(selectedFile == nil && summary == nil ? "Choose backup…" : "Choose another backup…") {
                importing = true
            }
            .accessibilityIdentifier("chooseBackup")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                if case .failure(let error) = result {
                    let reason = error as NSError
                    if reason.domain == NSCocoaErrorDomain && reason.code == NSUserCancelledError { return }
                }
                selectedFile = nil
                summary = nil
                restoreData = nil
                key = ""
                guard case .success(let url) = result else {
                    problem = "Couldn’t open the selected file. Check that it’s available in Files and try again."
                    return
                }
                run {
                    selectedFile = try await Task.detached(priority: .userInitiated) {
                        try Self.readBackup(url)
                    }.value
                }
            }
            if let file = selectedFile {
                SecureField("Recovery key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                Button("Verify backup") { verify(file) }
                    .accessibilityIdentifier("verifyBackup")
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let summary {
                Text("Backup verified. Expenses \(summary.expenses) · Pending \(summary.pending)")
                    .accessibilityIdentifier("backupVerified")
                if let ledger, eligibility == .empty, let restoreData {
                    Button("Restore journal") {
                        run { try await ledger.replaceJournal(.restore(restoreData)) }
                    }
                    .accessibilityIdentifier("restoreJournal")
                }
            }
            if busy && ledger == nil { ProgressView() }
            if let problem {
                Text(problem).foregroundStyle(Color.journalBody)
                    .accessibilityIdentifier("backupError")
            }
        } header: {
            Text(ledger == nil ? "Verify backup" : "Verify and restore").ledgerSectionLabel()
        }
        .ledgerRows()
        .task(id: ledger?.version) {
            guard let ledger else { return }
            eligibility = nil
            let state = try? await ledger.restoreEligibility()
            guard !Task.isCancelled else { return }
            eligibility = state
            if state != .empty { restoreData = nil }
        }
    }

    private nonisolated static func readBackup(_ url: URL) throws -> Data {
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
    }

    private func verify(_ file: Data) {
        let secret = key
        let session = ledger?.generation
        run {
            let (archive, fileID) = try await Task.detached(priority: .userInitiated) {
                (try JournalBackup.open(file: file, key: secret), JournalBackup.identifier(for: file))
            }.value
            let verified = try await LedgerStore.verifyArchive(archive)
            guard ledger?.generation == session else { return }
            JournalBackupStatus.recordVerification(fileID: fileID)
            onVerified()
            key = ""
            selectedFile = nil
            summary = verified
            // Only an explicitly requested restore writes to the live journal.
            // It checks emptiness again under the write transaction.
            restoreData = eligibility == .empty ? archive : nil
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        problem = nil
        let session = ledger?.generation
        Task { @MainActor in
            defer { busy = false }
            guard session == ledger?.generation else { return }
            do { try await action() }
            catch let error as JournalFileError { problem = error.localizedDescription }
            catch { problem = "Couldn’t check this backup. Check the file, key and available storage." }
        }
    }
}
