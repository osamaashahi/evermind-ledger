import SwiftUI
import UniformTypeIdentifiers
import UIKit

private func cancelledFileSelection(_ error: Error) -> Bool {
    let reason = error as NSError
    return error is CancellationError || (reason.domain == NSCocoaErrorDomain && reason.code == NSUserCancelledError)
}

private struct JournalDocument: FileDocument {
    static var readableContentTypes: [UTType] { JournalBackupFile.readableTypes + [.commaSeparatedText] }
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
        BackupCheckList(ledger: ledger, busy: $busy, activeBackup: backup, onVerified: { verifiedID in
            status = JournalBackupStatus.current()
            if verifiedID == backup?.fileID { finishBackup() }
        }) {
            backupSection
        } after: {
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
                      contentType: csv ? .commaSeparatedText : JournalBackupFile.type,
                      defaultFilename: csv ? "Sumrise-expenses-\(PurchaseDay.key(.now)).csv" : "Sumrise-\(PurchaseDay.key(.now)).sumrise") { result in
            document = nil
            switch result {
            case .success:
                if csv {
                    notice = "Expenses exported."
                } else if let backup {
                    status = JournalBackupStatus.recordExport(fileID: backup.fileID)
                    notice = "Backup exported. Choose the saved file below to verify it. Keep its recovery key separately."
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
            BackupCheckList(ledger: nil, busy: $busy, activeBackup: nil, onVerified: { _ in }) {
                Section {
                    Text("Keep Sumrise installed. Deleting the app can remove the only copy of your journal.")
                    Text("Unlock your iPhone, check available storage and try opening Sumrise again. If needed, update the app.")
                    Text("You can check a saved backup here and restore it on an iPhone with an empty journal.")
                }
                .ledgerRows()
            } after: { EmptyView() }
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

/// The picker and the selected bytes belong to the screen, not a reusable
/// List row that can leave the viewport while Files is presenting.
private struct BackupCheckList<Before: View, After: View>: View {
    let ledger: LedgerSession?
    @Binding var busy: Bool
    let activeBackup: JournalBackup?
    let onVerified: (Data) -> Void
    @ViewBuilder var before: () -> Before
    @ViewBuilder var after: () -> After
    @State private var eligibility: RestoreEligibility?
    @State private var importing = false
    @State private var selectedFile: JournalBackupFile?
    @State private var name: String?
    @State private var reveal = 0
    @State private var key = ""
    @State private var summary: BackupSummary?
    @State private var verifiedArchive: Data?
    @State private var mergePreview: MergePreview?
    @State private var merged: String?
    @State private var problem: String?
    @State private var verificationSession = UUID()

    private var guidance: String {
        guard ledger != nil else { return "Verification leaves your journal untouched." }
        if merged != nil { return "Choose another backup to check for more entries." }
        switch eligibility {
        case .empty: return "Verify the backup to see its contents. Tap Restore journal separately to load it into this empty journal. Restoring clears unsent text."
        case .currencyOnly, .history: return "Verify a backup to preview missing entries. Nothing changes until you tap Merge backup."
        case nil: return "Verify the backup to see its contents."
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                before()
                checkSection
                after()
            }
            .onChange(of: reveal) {
                proxy.scrollTo("backupCheck", anchor: .top)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: JournalBackupFile.readableTypes) { result in
            if case .failure(let error) = result, cancelledFileSelection(error) { return }
            resetVerification()
            guard case .success(let url) = result else {
                problem = "Couldn’t open this file. Download the backup in Files and select it again."
                reveal &+= 1
                return
            }
            let session = verificationSession
            run {
                do {
                    let file = try await Task.detached(priority: .userInitiated) {
                        try JournalBackupFile(reading: url)
                    }.value
                    guard session == verificationSession else { return }
                    selectedFile = file
                    name = file.name
                } catch {
                    guard session == verificationSession else { return }
                    if let error = error as? JournalFileError {
                        problem = error.localizedDescription
                    } else {
                        problem = "Couldn’t read this file. Download the backup in Files and select it again."
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            resetVerification()
        }
        .onChange(of: ledger?.generation) { resetVerification() }
        .task(id: ledger?.version) {
            guard let ledger else { return }
            eligibility = nil
            mergePreview = nil
            let state = try? await ledger.restoreEligibility()
            guard !Task.isCancelled else { return }
            eligibility = state
        }
    }

    private var checkSection: some View {
        Section {
            Text(guidance).font(.footnote).foregroundStyle(Color.journalBody)
                .accessibilityIdentifier("restoreEligibility")
                .id("backupCheck")
            Button(selectedFile == nil && summary == nil ? "Choose backup…" : "Choose another backup…") {
                importing = true
            }
            .accessibilityIdentifier("chooseBackup")
            if let name {
                LabeledContent("Selected file") { Text(verbatim: name).lineLimit(2).truncationMode(.middle) }
                    .accessibilityIdentifier("selectedBackup")
            }
            if let file = selectedFile {
                if let activeBackup, file.matches(activeBackup) {
                    Button("Verify with the key shown above") { verify(file, secret: activeBackup.key) }
                        .accessibilityIdentifier("verifyBackup")
                } else {
                    SecureField("Paste recovery key", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                        .accessibilityIdentifier("backupRecoveryKey")
                    Button("Verify backup") { verify(file, secret: key) }
                        .accessibilityIdentifier("verifyBackup")
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let merged {
                Text(merged).accessibilityIdentifier("backupMerged")
            } else if let summary {
                Text("Backup verified. Expenses \(summary.expenses) · Pending \(summary.pending). Your journal is unchanged.")
                    .accessibilityIdentifier("backupVerified")
                if let ledger, let eligibility, let verifiedArchive {
                    if eligibility == .empty {
                        Button("Restore journal") {
                            run { try await ledger.replaceJournal(.restore(verifiedArchive)) }
                        }
                        .accessibilityIdentifier("restoreJournal")
                    } else {
                        mergeOptions(ledger, archive: verifiedArchive)
                    }
                }
            }
            if busy && ledger == nil { ProgressView() }
            if let problem {
                Text(problem).foregroundStyle(Color.journalBody)
                    .accessibilityIdentifier("backupError")
            }
        } header: {
            Text(eligibility == .empty ? "Verify and restore" : "Verify backup").ledgerSectionLabel()
        }
        .ledgerRows()
    }

    @ViewBuilder
    private func mergeOptions(_ ledger: LedgerSession, archive: Data) -> some View {
        if let preview = mergePreview {
            let hasAdditions = preview.expenses > 0 || preview.pending > 0
            VStack(alignment: .leading, spacing: 5) {
                Text(hasAdditions ? "To add · Expenses \(preview.expenses) · Pending \(preview.pending)" : "No new entries to add.")
                    .font(.body.weight(.medium))
                if preview.duplicates > 0 || preview.conflicts > 0 {
                    Text("Skipped · Duplicates \(preview.duplicates) · Conflicts \(preview.conflicts)")
                        .font(.footnote)
                }
                if preview.conflicts > 0 && ledger.snapshot?.currency == nil {
                    Text("Finish choosing your journal currency and verify again to include priced expenses.")
                        .font(.footnote)
                }
                if hasAdditions {
                    Text("Your entries and settings stay as they are. Saved answers are skipped. Deleted entries in this backup may return.")
                        .font(.footnote)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("mergePreview")
            if hasAdditions {
                Button("Merge backup") {
                    run {
                        let session = verificationSession
                        mergePreview = nil
                        try await ledger.mergeBackup(archive, expected: preview)
                        guard session == verificationSession else { return }
                        verifiedArchive = nil
                        merged = "Backup merged. New expenses \(preview.expenses) · New pending entries \(preview.pending). Existing entries are unchanged."
                    }
                }
                .accessibilityIdentifier("mergeBackup")
            }
        } else if !busy {
            Button("Refresh merge preview") {
                run { try await previewMerge(ledger, archive: archive) }
            }
            .accessibilityIdentifier("refreshMergePreview")
        }
    }

    private func previewMerge(_ ledger: LedgerSession, archive: Data) async throws {
        let session = verificationSession
        let preview = try await ledger.previewMerge(archive)
        guard session == verificationSession else { return }
        mergePreview = preview
    }

    private func resetVerification() {
        verificationSession = UUID()
        selectedFile = nil
        name = nil
        summary = nil
        verifiedArchive = nil
        mergePreview = nil
        merged = nil
        key = ""
        problem = nil
    }

    private func verify(_ file: JournalBackupFile, secret: String) {
        let verification = verificationSession
        let session = ledger?.generation
        run {
            let archive = try await Task.detached(priority: .userInitiated) {
                try JournalBackup.open(file: file.bytes, key: secret)
            }.value
            let verified = try await LedgerStore.verifyArchive(archive)
            // A slow or failed initial eligibility lookup must not consume a
            // valid file. Resolve the current state again after verification.
            let current = try? await ledger?.restoreEligibility()
            guard verification == verificationSession, ledger?.generation == session else { return }
            eligibility = current
            JournalBackupStatus.recordVerification(fileID: file.fileID)
            onVerified(file.fileID)
            key = ""
            selectedFile = nil
            summary = verified
            // Recovery help and an unavailable journal remain verification-only.
            guard let ledger, let current else { return }
            verifiedArchive = archive
            if current != .empty { try await previewMerge(ledger, archive: archive) }
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        problem = nil
        let session = ledger?.generation
        let verification = verificationSession
        Task { @MainActor in
            defer { busy = false; reveal &+= 1 }
            guard session == ledger?.generation, verification == verificationSession else { return }
            do { try await action() }
            catch let error as JournalFileError { problem = error.localizedDescription }
            catch let error as LedgerError { problem = error.localizedDescription }
            catch { problem = "Couldn’t check this backup. Check the file, key and available storage." }
        }
    }
}
