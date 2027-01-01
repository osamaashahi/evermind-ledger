import SwiftUI

struct JournalDataView: View {
    let ledger: LedgerSession
    @Environment(\.scenePhase) private var phase
    @State private var busy = false
    @State private var erasing = false
    @State private var confirmation = ""
    @State private var notice: String?

    var body: some View {
        List {
            Section {
                Button("Erase journal…", role: .destructive) {
                    confirmation = ""
                    erasing = true
                }
                .accessibilityIdentifier("eraseJournal")
            } footer: {
                Text("Removes all journal data from this iPhone. This cannot be undone.")
            }
            .ledgerRows()
        }
        .ledgerList("Journal data")
        .disabled(busy || ledger.isBusy)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .interactiveDismissDisabled(busy)
        .navigationBarBackButtonHidden(busy)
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
            Text("This deletes all expenses, edits, pending items, drafts and older records. This cannot be undone. Type ERASE to confirm.")
        }
        .alert("Journal data", isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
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
            catch { notice = "Couldn’t erase this journal." }
        }
    }
}

struct JournalRecoveryHelp: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Keep Sumrise installed. Deleting the app removes the journal on this iPhone.")
                    Text("Unlock your iPhone, check available storage and try opening Sumrise again. If needed, update the app.")
                }.ledgerRows()
            }
            .ledgerList("Opening your journal")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
