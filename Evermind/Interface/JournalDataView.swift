import SwiftUI
import UniformTypeIdentifiers
import UIKit

private func cancelledFileSelection(_ error: Error) -> Bool {
    let reason = error as NSError
    return error is CancellationError || (reason.domain == NSCocoaErrorDomain && reason.code == NSUserCancelledError)
}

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
    @State private var clipboardChange: Int?
    @State private var copied = false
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
            BackupCheckSection(ledger: ledger, busy: $busy) { verifiedID in
                status = JournalBackupStatus.current()
                if verifiedID == backup?.fileID { finishBackup() }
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
                      defaultFilename: csv ? "Sumrise-expenses-\(PurchaseDay.key(.now)).csv" : "Sumrise-\(PurchaseDay.key(.now)).sumrise") { result in
            document = nil
            switch result {
            case .success:
                if csv {
                    notice = "Expenses exported."
                } else if let backup {
                    status = JournalBackupStatus.recordExport(fileID: backup.fileID)
                    notice = "Backup exported. Choose the saved file and enter its key to verify it."
                }
            case .failure(let error):
                if !cancelledFileSelection(error) {
                    notice = "Couldn’t save the file. Check the destination and try again."
                }
            }
        }
        .onChange(of: exporting) { _, visible in
            // Some picker cancellations only reset the presentation binding.
            if !visible { document = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            finishBackup()
        }
        .onDisappear { clearClipboard() }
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
                Text("Save this key in a password manager before leaving. Copy keeps it on this iPhone for one minute. Sumrise cannot recover a lost key.")
                HStack {
                    Text(verbatim: backup.key)
                        .font(.system(.body, design: .monospaced))
                        .privacySensitive().accessibilityIdentifier("backupKey")
                    Button(copied ? "Copied" : "Copy") { copyKey(backup.key) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(copied ? "Recovery key copied" : "Copy recovery key")
                        .accessibilityIdentifier("copyBackupKey")
                        .task(id: clipboardChange) {
                            guard copied else { return }
                            do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            copied = false
                        }
                }
                Toggle("I saved the recovery key", isOn: $recordedKey)
                Button("Save encrypted backup") { export(backup.file, asCSV: false) }
                    .disabled(!recordedKey)
                Button("Clear key and finish", action: finishBackup)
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

    private func copyKey(_ key: String) {
        let board = UIPasteboard.general
        board.setItems([[UTType.utf8PlainText.identifier: key]], options: [
            .localOnly: true, .expirationDate: Date().addingTimeInterval(60)
        ])
        clipboardChange = board.changeCount
        copied = true
    }

    private func clearClipboard() {
        // Never inspect or clear a later copy made by the user in another app.
        guard let clipboardChange else { return }
        let board = UIPasteboard.general
        if board.changeCount == clipboardChange { board.items = [] }
        self.clipboardChange = nil
        copied = false
    }

    private func finishBackup() {
        clearClipboard()
        backup = nil
        recordedKey = false
        document = nil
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
                BackupCheckSection(ledger: nil, busy: $busy) { _ in }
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
    let onVerified: (Data) -> Void
    @State private var eligibility: RestoreEligibility?
    @State private var importing = false
    @State private var selectedFile: Data?
    @State private var key = ""
    @State private var summary: BackupSummary?
    @State private var restoreData: Data?
    @State private var problem: String?
    @State private var verificationSession = UUID()

    private var guidance: String {
        guard ledger != nil else { return "Verification leaves your journal untouched." }
        switch eligibility {
        case .empty: return "This journal is empty. Verify the backup before restoring. A restore clears unsent text."
        case .currencyOnly:
            if summary != nil {
                return "Only the currency setting remains. Erase this journal to reset it, then reopen the verified backup to restore."
            }
            return "Only the currency setting remains. Verify the backup here before resetting the journal."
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
                if case .failure(let error) = result, cancelledFileSelection(error) { return }
                resetVerification()
                guard case .success(let url) = result else {
                    problem = "Couldn’t open the selected file. Check that it’s available in Files and try again."
                    return
                }
                let session = verificationSession
                run {
                    let bytes = try await Task.detached(priority: .userInitiated) {
                        try Self.readBackup(url)
                    }.value
                    if session == verificationSession { selectedFile = bytes }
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            resetVerification()
        }
        .task(id: ledger?.version) {
            guard let ledger else { return }
            eligibility = nil
            let state = try? await ledger.restoreEligibility()
            guard !Task.isCancelled else { return }
            eligibility = state
            if state != .empty { restoreData = nil }
        }
    }

    private func resetVerification() {
        verificationSession = UUID()
        selectedFile = nil
        summary = nil
        restoreData = nil
        key = ""
        problem = nil
    }

    private nonisolated static func readBackup(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            result = Result { try readBytes(file) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw JournalFileError.invalid }
        return try result.get()
    }

    private nonisolated static func readBytes(_ url: URL) throws -> Data {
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
        let verification = verificationSession
        let session = ledger?.generation
        run {
            let (archive, fileID) = try await Task.detached(priority: .userInitiated) {
                (try JournalBackup.open(file: file, key: secret), JournalBackup.identifier(for: file))
            }.value
            let verified = try await LedgerStore.verifyArchive(archive)
            // A slow or failed initial eligibility lookup must not consume a
            // valid file. Resolve the current state again after verification.
            let current = try? await ledger?.restoreEligibility()
            guard verification == verificationSession, ledger?.generation == session else { return }
            eligibility = current
            JournalBackupStatus.recordVerification(fileID: fileID)
            onVerified(fileID)
            key = ""
            selectedFile = nil
            summary = verified
            // Only an explicitly requested restore writes to the live journal.
            // It checks emptiness again under the write transaction.
            restoreData = current == .empty ? archive : nil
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
