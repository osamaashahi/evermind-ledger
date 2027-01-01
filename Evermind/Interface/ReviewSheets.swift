import SwiftUI

struct CurrencySheet: View {
    enum Mode { case firstChoice, changeDefault }

    let ledger: LedgerSession
    let mode: Mode
    @State private var proposed: LedgerCurrency?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var prices: [UUID: String] = [:]
    @State private var failure: String?
    @State private var applying = false
    private var choosingFirst: Bool { mode == .changeDefault && ledger.snapshot?.currency == nil }
    private var hint: LedgerCurrency? {
        guard let snapshot = ledger.snapshot else { return nil }
        return snapshot.messages.currencyHint(for: snapshot.pending)
    }
    private var suggested: LedgerCurrency? { hint ?? LedgerCurrency.suggested }
    private let currencies = LedgerCurrency.availableCodes.compactMap { LedgerCurrency.lookup($0) }

    init(ledger: LedgerSession, mode: Mode = .firstChoice) {
        self.ledger = ledger
        self.mode = mode
    }

    private var matches: [LedgerCurrency] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return currencies.filter {
            term.isEmpty || $0.code.localizedCaseInsensitiveContains(term)
                || $0.name.localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if mode == .changeDefault, let current = ledger.snapshot?.currency {
                    Section {
                        LabeledContent("Current default", value: current.code)
                    } footer: {
                        Text("Choose a currency for new expenses. Existing prices and currencies stay the same.")
                            .foregroundStyle(Color.journalBody)
                    }
                    .ledgerRows()
                } else if mode == .firstChoice {
                    Section {
                        ForEach(ledger.snapshot?.pending ?? []) { draft in
                            LabeledContent([draft.item, draft.variety, draft.quantity, draft.shop].compactMap { $0 }.joined(separator: " · ")) {
                                TextField("Amount", text: Binding(
                                    get: { prices[draft.id] ?? draft.amount },
                                    set: { prices[draft.id] = $0 }
                                ))
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(Color.daybookInk)
                                .accessibilityLabel("Amount for \(draft.item)")
                            }
                        }
                    } header: {
                        Text("Waiting to save").ledgerSectionLabel()
                    } footer: {
                        Text("Tap a price to correct it. Your choice saves these expenses and sets the currency for future entries.")
                            .foregroundStyle(Color.journalBody)
                    }
                    .ledgerRows()
                    if search.isEmpty, let suggested {
                        Section {
                            row(suggested, suggested: true)
                        } header: {
                            Text("Suggested").ledgerSectionLabel()
                        }
                        .ledgerRows()
                    }
                }
                Section {
                    ForEach(matches, id: \.code) { currency in
                        row(currency, suggested: false)
                    }
                    if matches.isEmpty { Text("No matching currencies").foregroundStyle(Color.journalBody) }
                } header: {
                    Text("Choose a currency").ledgerSectionLabel()
                }
                .ledgerRows()
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name or currency code")
            .ledgerList(choosingFirst ? "Choose currency" : (mode == .changeDefault ? "Change currency" : "Which currency?"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(mode == .changeDefault ? "Cancel" : "Later") { dismiss() }
                        .accessibilityIdentifier("dismissCurrency")
                }
            }
            .alert(choosingFirst ? "Choose default currency?" : (mode == .changeDefault ? "Change default currency?" : "Use a different currency?"), isPresented: Binding(
                get: { proposed != nil }, set: { if !$0 { proposed = nil } }
            ), presenting: proposed) { currency in
                Button("Use \(currency.code)") { apply(currency, overriding: hint) }
                    .accessibilityIdentifier("confirmCurrencyChange")
                Button("Cancel", role: .cancel) {}
                    .accessibilityIdentifier("cancelCurrencyChange")
            } message: { currency in
                if mode == .firstChoice, let hint {
                    Text("Your entry says \(hint.code). Save the waiting amounts in \(currency.code) instead, without converting them?")
                } else {
                    Text("New expenses will use \(currency.name) (\(currency.code)). Existing prices and currencies stay the same.")
                }
            }
            .alert(mode == .changeDefault ? "Couldn’t change currency" : "Check your price", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(failure ?? "") }
            .disabled(ledger.isBusy || applying)
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .interactiveDismissDisabled(ledger.isBusy)
    }

    private func apply(_ currency: LedgerCurrency, overriding original: LedgerCurrency? = nil) {
        guard !applying, !ledger.isBusy else { return }
        applying = true
        Task {
            defer { applying = false }
            do {
                switch mode {
                case .firstChoice:
                    try await ledger.apply(.confirm(currency, prices: prices, overriding: original))
                case .changeDefault:
                    try await ledger.apply(.setDefault(currency))
                    UIAccessibility.post(notification: .announcement, argument: "Default currency changed to \(currency.code).")
                }
                dismiss()
            } catch {
                search = ""
                let hint = mode == .firstChoice ? " You can edit the amount above the currency list." : ""
                failure = error.localizedDescription + hint
            }
        }
    }

    private func row(_ currency: LedgerCurrency, suggested: Bool) -> some View {
        let isCurrent = mode == .changeDefault && ledger.snapshot?.currency == currency
        return Button {
            if mode == .changeDefault || (hint != nil && hint != currency) {
                proposed = currency
            } else {
                apply(currency)
            }
        } label: {
            HStack(spacing: 12) {
                Text(currency.code)
                    .font(.journalMeta(.subheadline))
                    .foregroundStyle(suggested ? Color.journalOnAction : Color.daybookInk)
                    .frame(minWidth: 52, minHeight: 34)
                    .background(suggested ? Color.journalAction : Color.journalPale, in: RoundedRectangle(cornerRadius: 6))
                Text(currency.name).foregroundStyle(Color.daybookInk)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: isCurrent ? "checkmark" : "arrow.right").font(.footnote.bold())
                    .foregroundStyle(Color.accentColor)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(isCurrent || (mode == .changeDefault && ledger.snapshot?.pending.isEmpty != true))
        .accessibilityLabel(isCurrent ? "Current default, \(currency.name), \(currency.code)" : "Use \(currency.name), \(currency.code)")
        .accessibilityIdentifier(suggested ? "currencySuggestion" : "currency-\(currency.code)")
    }
}

private struct AppearancePreview: View {
    let showSundial: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let day = PurchaseDay.key(Date())
        VStack(alignment: .trailing, spacing: 0) {
            if showSundial {
                Sundial(day: day)
                    .frame(width: 82, height: 82)
                    .padding(.trailing, 18)
            }
            AlpineRidge(fractions: [0.15, 0, 0.38, 0.42, 1, 0.27, 0.65],
                        active: 6, phase: LunarPhase(day: day))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(false)
        .accessibilityLabel(scheme == .dark ? "Alpine in Ink" : "Alpine in Paper")
        .accessibilityValue(showSundial ? "Sundial visible" : "Sundial hidden")
        .accessibilityIdentifier(scheme == .dark ? "preview-Ink" : "preview-Paper")
    }
}

struct AboutSheet: View {
    @AppStorage("daybookShowSundial") private var showSundial = true
    @AppStorage("daybookPeriod") private var period = DaybookPeriod.daily
    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode
    @Environment(JournalLock.self) private var lock
    let ledger: LedgerSession
    @State private var changingCurrency = false
    @State private var choosingPending = false
    @State private var biometry = DeviceAuthentication.biometricName
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(DaybookAppearance.system)
                        Text("Paper").tag(DaybookAppearance.light)
                        Text("Ink").tag(DaybookAppearance.dark)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("appearance")
                    Toggle("Show Sundial", isOn: $showSundial)
                        .accessibilityHint("Shows the sun or moon beside the Daybook total.")
                        .accessibilityIdentifier("showSundial")
                    AppearancePreview(showSundial: showSundial)
                        .id(appearance)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.conversation)
                } header: {
                    Text("Appearance").ledgerSectionLabel()
                }
                .ledgerRows()
                Section {
                    Picker("Daybook view", selection: $period) {
                        ForEach(DaybookPeriod.allCases, id: \.rawValue) { view in
                            Text(view.rawValue).tag(view)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("daybookPeriod")
                    if let snapshot = ledger.snapshot, let currency = snapshot.currency {
                        LabeledContent("Default currency", value: currency.code)
                            .accessibilityIdentifier("defaultCurrency")
                        Button("Change currency") { changingCurrency = true }
                            .disabled(ledger.isBusy || !snapshot.pending.isEmpty)
                            .accessibilityHint("Choose the currency for future expenses.")
                            .accessibilityIdentifier("changeCurrency")
                        if !snapshot.pending.isEmpty {
                            Text("Save or delete pending expenses before changing the currency.")
                                .font(.footnote)
                                .foregroundStyle(Color.journalPending)
                        }
                    } else {
                        let suggested = ledger.entryCurrency()
                        LabeledContent("Default currency", value: suggested.map { "\($0.code) (iPhone)" } ?? "Unselected")
                            .accessibilityIdentifier("defaultCurrency")
                        if ledger.snapshot?.pending.isEmpty == true {
                            Button("Choose currency") { changingCurrency = true }
                                .disabled(ledger.isBusy)
                                .accessibilityIdentifier("changeCurrency")
                        } else {
                            Button("Choose a currency for pending expenses") { choosingPending = true }
                                .font(.footnote).disabled(ledger.isBusy)
                        }
                    }
                    LabeledContent("Storage", value: "This iPhone")
                    NavigationLink("Journal data") { JournalDataView(ledger: ledger) }
                        .accessibilityIdentifier("journalData")
                } header: {
                    Text("Your ledger").ledgerSectionLabel()
                }
                .ledgerRows()
                Section {
                    Toggle("Require \(biometry)", isOn: Binding(
                        get: { lock.enabled }, set: { lock.setEnabled($0) }
                    ))
                    .disabled(lock.authenticating)
                    .accessibilityIdentifier("requireFaceID")
                } header: {
                    Text("Privacy").ledgerSectionLabel()
                } footer: {
                    if let message = lock.message {
                        Text(message).foregroundStyle(Color.journalBody)
                            .accessibilityIdentifier("faceIDError")
                    } else {
                        Text("Lock Sumrise when you leave the app. You can also unlock with your iPhone passcode.")
                            .foregroundStyle(Color.journalBody)
                    }
                }
                .ledgerRows()
                Section {
                    Text("Use sample expenses only. Your journal lives on this iPhone and is excluded from device backups.")
                    Text("Deleting an expense also deletes its edits and linked records.")
                } header: {
                    Text("Test build").ledgerSectionLabel()
                }
                .ledgerRows()
            }
            .ledgerList("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationCornerRadius(25)
        .presentationBackground(Color.conversation)
        .presentationDetents([.large])
        .onDisappear { lock.clearSetupMessage() }
        .sheet(isPresented: $choosingPending) {
            CurrencySheet(ledger: ledger).modifier(PrivacyCover())
        }
        .sheet(isPresented: $changingCurrency) {
            CurrencySheet(ledger: ledger, mode: .changeDefault)
                .tint(.accentColor)
                .modifier(PrivacyCover())
        }
    }
}
