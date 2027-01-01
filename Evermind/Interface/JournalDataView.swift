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

    private var suggestedFilename: String {
        if csv { return "Sumrise-expenses-\(PurchaseDay.key(.now)).csv" }
        let reference = backup.map { "-" + JournalBackupStatus.reference(for: $0.fileID) } ?? ""
        return "Sumrise-\(PurchaseDay.key(.now))\(reference).sumrise"
    }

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
                      defaultFilename: suggestedFilename) { result in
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
                LabeledContent("Last file ID", value: status.reference)
                LabeledContent("Verified", value: status.verifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Not yet")
            }
            if let backup {
                LabeledContent("New file ID", value: JournalBackupStatus.reference(for: backup.fileID))
                Text("Save this recovery key with the file ID in your password manager. Every new export has its own key. Copy keeps it on this iPhone for one minute.")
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
private struct BackupCheckList: View {
    let ledger: LedgerSession?
    @Binding var busy: Bool
    let activeBackup: JournalBackup?
    let onVerified: (Data) -> Void
    private let before: AnyView
    private let after: AnyView

    // Build the surrounding sections on the main actor. File and key handling
    // never needs to carry their generic View conformances into other tasks.
    init<Before: View, After: View>(ledger: LedgerSession?, busy: Binding<Bool>, activeBackup: JournalBackup?,
                                   onVerified: @escaping (Data) -> Void, @ViewBuilder before: () -> Before,
                                   @ViewBuilder after: () -> After) {
        self.ledger = ledger
        self._busy = busy
        self.activeBackup = activeBackup
        self.onVerified = onVerified
        self.before = AnyView(before())
        self.after = AnyView(after())
    }

    @FocusState private var keyFocused: Bool
    @State private var importing = false
    @State private var selectedFile: JournalBackupFile?
    @State private var name: String?
    @State private var reveal = 0
    @State private var key = ""
    @State private var verified: VerifiedBackup?
    @State private var showingResult = false
    @State private var merged: String?
    @State private var problem: String?
    @State private var verificationSession = UUID()

    var body: some View {
        ScrollViewReader { proxy in
            List {
                before
                checkSection
                after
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
        .sheet(isPresented: $showingResult, onDismiss: {
            if merged != nil { verified = nil }
        }) {
            if let verified {
                BackupResultSheet(backup: verified, ledger: ledger) { merged = $0 }
                    .modifier(PrivacyCover())
            }
        }
    }

    private var checkSection: some View {
        Section {
            Text(ledger == nil ? "Verification leaves your journal untouched." :
                    "Verify a backup to preview missing entries or restore an empty journal.")
                .font(.footnote).foregroundStyle(Color.journalBody)
                .accessibilityIdentifier("restoreEligibility")
                .id("backupCheck")
            Button(name == nil ? "Choose backup…" : "Choose another backup…") {
                #if DEBUG && targetEnvironment(simulator)
                let environment = ProcessInfo.processInfo.environment
                if environment["SUMRISE_BACKUP_FIXTURE"] == "1",
                   UUID(uuidString: environment["EVERMIND_UI_TEST_ID"] ?? "") != nil {
                    resetVerification()
                    let session = verificationSession
                    run {
                        let (file, secret) = try await JournalBackupFile.testFixture()
                        guard session == verificationSession else { return }
                        selectedFile = file
                        name = file.name
                        key = secret
                    }
                    return
                }
                #endif
                importing = true
            }
            .accessibilityIdentifier("chooseBackup")
            if let name {
                LabeledContent("Selected file") { Text(verbatim: name).lineLimit(2).truncationMode(.middle) }
                    .accessibilityIdentifier("selectedBackup")
            }
            if let file = selectedFile {
                LabeledContent("File ID", value: file.reference)
                    .accessibilityIdentifier("selectedFileID")
                if let status = JournalBackupStatus.current() {
                    Text(status.matches(fileID: file.fileID)
                         ? "Matches the last export from this iPhone."
                         : "This file differs from the last export on this iPhone. Use the key saved with this file.")
                        .font(.footnote).foregroundStyle(Color.journalBody)
                }
                if let activeBackup, file.matches(activeBackup) {
                    Button("Verify with the key shown above") { verify(file, secret: activeBackup.key) }
                        .accessibilityIdentifier("verifyBackup")
                } else {
                    keyEntry(file)
                }
            }
            if let merged {
                Text(merged).accessibilityIdentifier("lastBackupMerge")
            } else if verified != nil {
                Button("Review verified backup") { showingResult = true }
                    .accessibilityIdentifier("showBackupResult")
            }
            if busy && ledger == nil { ProgressView() }
            if let problem {
                Text(problem).foregroundStyle(Color.journalBody)
                    .accessibilityIdentifier("backupError")
            }
        } header: {
            Text(ledger == nil ? "Verify backup" : "Verify and import").ledgerSectionLabel()
        }
        .ledgerRows()
    }

    @ViewBuilder
    private func keyEntry(_ file: JournalBackupFile) -> some View {
        let input = RecoveryKeyInput(key)
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Recovery key").font(.subheadline.weight(.medium))
                Spacer()
                if !key.isEmpty {
                    Button("Clear") { key = ""; keyFocused = true }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Clear recovery key")
                }
            }
            SecureField("Paste the key for this file", text: $key)
                .focused($keyFocused)
                .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                .keyboardType(.asciiCapable).submitLabel(.done)
                .frame(minHeight: 44)
                .onChange(of: key) { problem = nil }
                .onSubmit { keyFocused = false }
                .accessibilityIdentifier("backupRecoveryKey")
            if input.bytes == nil {
                Text(input.count == 0
                     ? "Use the 44-character key copied when you exported this backup."
                     : "\(input.count) characters entered. Check that you copied the full key, including the final = sign.")
                    .font(.footnote).foregroundStyle(Color.journalBody)
            } else {
                Text("Key format recognized. Verify to check the match.")
                    .font(.footnote).foregroundStyle(Color.journalBody)
            }
        }
        Button("Verify backup") { verify(file, secret: key) }
            .accessibilityIdentifier("verifyBackup")
            .disabled(input.bytes == nil)
    }

    private func resetVerification() {
        verificationSession = UUID()
        selectedFile = nil
        name = nil
        showingResult = false
        verified = nil
        merged = nil
        key = ""
        problem = nil
    }

    private func verify(_ file: JournalBackupFile, secret: String) {
        keyFocused = false
        let verification = verificationSession
        let session = ledger?.generation
        run {
            let archive = try await Task.detached(priority: .userInitiated) {
                try JournalBackup.open(file: file.bytes, key: secret)
            }.value
            let summary: BackupSummary
            do { summary = try await LedgerStore.verifyArchive(archive) }
            catch { throw JournalFileError.archiveContents }
            guard verification == verificationSession, ledger?.generation == session else { return }
            JournalBackupStatus.recordVerification(fileID: file.fileID)
            onVerified(file.fileID)
            key = ""
            selectedFile = nil
            verified = VerifiedBackup(name: file.name, summary: summary, archive: ledger == nil ? nil : archive)
            showingResult = true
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

private struct VerifiedBackup {
    let name: String
    let summary: BackupSummary
    let archive: Data?
}

/// File verification only opens this sheet. The journal is read again here
/// so a stale or unavailable destination can never silently hide the next step.
private struct BackupResultSheet: View {
    let backup: VerifiedBackup
    let ledger: LedgerSession?
    let onMerged: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var step = Step.checking
    @State private var applying = false
    @State private var retry = 0

    private enum Step {
        case checking
        case restore
        case merge(MergePreview)
        case failed(String)
        case complete(String)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("Backup verified").font(.journal(.title2)).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("backupVerified")
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("closeBackupResult")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: backup.name).font(.footnote).lineLimit(2).truncationMode(.middle)
                    VStack(spacing: 8) {
                        LabeledContent("Expenses in backup", value: backup.summary.expenses.formatted())
                        LabeledContent("Pending entries", value: backup.summary.pending.formatted())
                    }
                    .monospacedDigit().padding(14).ledgerPanel()
                    if let ledger {
                        details(ledger)
                    } else {
                        Text("This journal couldn’t open. Verification leaves it untouched. You can restore this backup on an iPhone with an empty journal.")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let ledger, let archive = backup.archive {
                actions(ledger, archive: archive)
            }
        }
        .foregroundStyle(Color.daybookInk)
        .padding(.horizontal, 21).padding(.top, 13).padding(.bottom, 18)
        .disabled(applying)
        .interactiveDismissDisabled(applying)
        .overlay { if applying { ProgressView() } }
        .presentationDetents(size.isAccessibilitySize ? [.large] : [.height(466), .large])
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .task(id: retry) { await prepare() }
    }

    @ViewBuilder
    private func details(_ ledger: LedgerSession) -> some View {
        switch step {
        case .checking:
            ProgressView("Checking your journal…")
        case .restore:
            Text("Your journal is empty.").font(.body.weight(.medium))
            Text("Restore the entries, history and currency choices in this backup. Any unsent text will clear.")
                .font(.subheadline)
        case .merge(let preview):
            let hasAdditions = preview.expenses > 0 || preview.pending > 0
            Text(hasAdditions ? "New expenses \(preview.expenses) · New pending \(preview.pending)" :
                    "No new entries to add.")
                .font(.body.weight(.medium))
                .accessibilityIdentifier("mergePreview")
            if preview.duplicates > 0 {
                Text("Already in your journal · \(preview.duplicates)").font(.subheadline)
            }
            if preview.conflicts > 0 {
                Text("Skipped conflicts · \(preview.conflicts). Existing entries and currency settings take priority.")
                    .font(.subheadline)
                if ledger.snapshot?.currency == nil {
                    Text("Finish choosing your journal currency and verify again to include priced expenses.")
                        .font(.footnote)
                }
            }
            if hasAdditions {
                Text("Only missing entries will be added. Your entries and settings stay as they are. Saved answers are skipped. Previously deleted entries may return.")
                    .font(.footnote).foregroundStyle(Color.journalBody)
            }
        case .failed(let message):
            Text(message).accessibilityIdentifier("backupPreviewError")
        case .complete(let message):
            Text(message).font(.body.weight(.medium)).accessibilityIdentifier("backupMerged")
        }
    }

    @ViewBuilder
    private func actions(_ ledger: LedgerSession, archive: Data) -> some View {
        switch step {
        case .restore:
            Button("Restore journal") {
                apply(ledger) { try await ledger.replaceJournal(.restore(archive)) }
            }
            .buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("restoreJournal")
        case .merge(let preview):
            Button("Merge backup") {
                apply(ledger) {
                    try await ledger.mergeBackup(archive, expected: preview)
                    let message = "Backup merged. New expenses \(preview.expenses) · New pending entries \(preview.pending). Existing entries are unchanged."
                    step = .complete(message)
                    onMerged(message)
                }
            }
            .buttonStyle(LedgerButtonStyle())
            .disabled(preview.expenses == 0 && preview.pending == 0)
            .accessibilityIdentifier("mergeBackup")
        case .failed:
            Button("Refresh preview") { retry += 1 }
                .buttonStyle(LedgerButtonStyle())
                .accessibilityIdentifier("retryBackupPreview")
        case .checking, .complete:
            EmptyView()
        }
    }

    private func prepare() async {
        guard let ledger, let archive = backup.archive else { return }
        step = .checking
        do {
            let eligibility = try await ledger.restoreEligibility()
            try Task.checkCancellation()
            if eligibility == .empty {
                step = .restore
            } else {
                let preview = try await ledger.previewMerge(archive)
                try Task.checkCancellation()
                step = .merge(preview)
            }
        } catch {
            guard !Task.isCancelled else { return }
            step = .failed("Your backup is verified. We couldn’t check the current journal. Refresh the preview to try again.")
        }
    }

    private func apply(_ ledger: LedgerSession, action: @escaping @MainActor () async throws -> Void) {
        guard !applying else { return }
        applying = true
        let generation = ledger.generation
        Task { @MainActor in
            defer { applying = false }
            guard ledger.generation == generation else { return }
            do { try await action() }
            catch let error as JournalFileError { step = .failed(error.localizedDescription) }
            catch let error as LedgerError { step = .failed(error.localizedDescription) }
            catch { step = .failed("Couldn’t import this backup. Check available storage and refresh the preview.") }
        }
    }
}
