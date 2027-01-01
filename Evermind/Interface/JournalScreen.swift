import SwiftUI

struct JournalScreen: View {
    let ledger: LedgerSession
    @State private var composers = ChatComposers()
    @State private var page: JournalPage = .day
    @State private var selectedDay: String?
    @State private var navigation = JournalNavigation()
    // Keep the read-only flag alongside the draft across journal rebuilds.
    @State private var asking = false
    @State private var history: [JournalPage] = []

    var body: some View {
        // An individual deletion invalidates open editors and cached rows.
        // Keep the user's unsent text and place in the same journal.
        JournalContent(ledger: ledger, composers: $composers, page: $page,
                       selectedDay: $selectedDay, navigation: $navigation, history: $history, asking: $asking)
            .id(ledger.generation)
            .onChange(of: ledger.generation) {
                if case .message = page { page = history.popLast() ?? .day }
            }
    }
}

private struct JournalContent: View {
    let ledger: LedgerSession
    @Binding var composers: ChatComposers
    @Binding var page: JournalPage
    @Binding var selectedDay: String?
    @Binding var navigation: JournalNavigation
    @Binding var history: [JournalPage]
    @Binding var asking: Bool
    @State private var priceInput: ChatInput?
    @State private var sending = false
    @State private var savedCount = 0
    @State private var receipt: JournalReceipt?
    @State private var deletingEntries = false
    @State private var inputError: String?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var sheet: ConversationSheet?
    @State private var pendingChoice = false
    @State private var notice: String?
    @State private var today = PurchaseDay.key(Date())
    @FocusState private var typing: Bool
    @FocusState private var searching: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let current = ledger.snapshot {
                journal(current)
            } else if let reason = ledger.unavailable {
                ContentUnavailableView {
                    Label("\(EvermindApp.displayName) unavailable", systemImage: "lock")
                } description: {
                    Text(reason)
                } actions: {
                    Button("Try again") { Task { await ledger.load() } }
                }
            } else {
                ProgressView("Opening \(EvermindApp.displayName)…")
            }
        }
        .background(Color.conversation.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: savedCount)
        .onChange(of: ledger.snapshot) { previous, current in
            if let previous, let current {
                if previous.purchases != current.purchases || previous.waitingForPrice != current.waitingForPrice {
                    receipt = JournalReceipt(from: previous, to: current)
                    if receipt != nil { inputError = nil }
                }
                // One confirmation per commit, even for a whole shopping list.
                if phase == .active, current.purchases.count > previous.purchases.count {
                    savedCount += 1
                }
                if current.currency == nil && current.pending.contains(where: { draft in
                    !previous.pending.contains(where: { $0.id == draft.id })
                }) {
                    // A manual entry owns its own nested currency sheet.
                    if sheet?.id != "manual", sheet?.id != "book" {
                        pendingChoice = true
                        if sheet == nil { showQueuedChoice() }
                    }
                }
                if case .message(let id) = page, let message = current.messages.first(where: { $0.id == id }),
                   !message.unfinished { back() }
                announceChanges(from: previous, to: current)
            }
        }
        .onChange(of: readyForEditor, initial: true) { _, message in
            if let message {
                back()
                present(.review(message))
            }
        }
        .onChange(of: typing) { _, focused in
            if !focused, let id = ledger.snapshot?.activeChatID,
               composers.texts[id]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                asking = false
            }
        }
        .onChange(of: phase) { _, value in
            if value == .active { today = PurchaseDay.key(Date()) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = PurchaseDay.key(Date())
        }
        .sheet(item: $sheet, onDismiss: showQueuedChoice) { destination in
            Group {
                if let current = ledger.snapshot {
                    switch destination {
                    case .manual:
                        DaybookExpenseSheet(ledger: ledger, day: page == .day ? selectedDay : nil)
                    case .result(let text, let query):
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                DaybookSheetTitle(title: "Spending")
                                SpendingResult(ledger: ledger, query: query, question: text)
                            }.padding(20)
                        }
                    case .dates: JournalCalendar(selected: selectedDay ?? today) { sheet = nil; perform(.day($0)) }
                    case .book: PriceBook(ledger: ledger)
                    case .compare(let purchase, let offer):
                        ComparePrice(ledger: ledger, purchase: purchase, offer: offer)
                    case .allSpending: SpendingSheet(ledger: ledger)
                    case .currency: CurrencySheet(ledger: ledger)
                    case .about: AboutSheet(ledger: ledger)
                    case .spending: SpendingSheet(ledger: ledger, filter: todayFilter)
                    case .edit(let purchase): DaybookExpenseSheet(ledger: ledger, purchase: purchase)
                    case .price(let original, let part, let number):
                        PendingPriceFlow(ledger: ledger, message: original, part: part, number: number,
                                         batch: page == .pending)
                    case .review(let message): MessageReviewSheet(ledger: ledger, message: message)
                    }
                }
            }
            .tint(.accentColor)
            .presentationBackground(Color.conversation)
            .modifier(PrivacyCover())
        }
        .alert("Couldn’t finish", isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(notice ?? "") }
        .confirmationDialog("Which item needs this price?", isPresented: Binding(
            get: { priceInput != nil }, set: { if !$0 { priceInput = nil } }
        ), titleVisibility: .visible, presenting: priceInput) { input in
            if let snapshot = ledger.snapshot {
                ForEach(snapshot.waitingForPrice) { part in
                    if let entry = snapshot.messages.first(where: { $0.id == part.messageID }) {
                        Button("\(part.item) · \(dayLabel(entry.input.day, today: today))") {
                            composers.finish(input, succeeded: true)
                            present(.price(entry, part, input))
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var todayFilter: SpendingFilter {
        SpendingFilter(journalDay: page == .day ? (selectedDay ?? today) : today, today: today)
    }

    private func fill(_ example: String) {
        guard !sending, let id = ledger.snapshot?.activeChatID else { return }
        composers.update(example, in: id, day: destinationDay)
        typing = true
    }

    private func showQueuedChoice() {
        guard pendingChoice else { return }
        pendingChoice = false
        guard ledger.snapshot?.currency == nil, ledger.snapshot?.pending.isEmpty == false else { return }
        present(.currency)
    }

    private func present(_ destination: ConversationSheet) {
        typing = false
        // A manual entry started during prediction should return to the journal
        // even if the prediction finishes while the user is editing.
        if case .review(let turn) = destination, turn.suggestionAttempt != nil,
           case .message = page { back() }
        sheet = destination
    }

    private func change(_ action: LedgerSession.Change) {
        guard !ledger.isBusy else { return }
        Task {
            do { try await ledger.apply(action) }
            catch { notice = error.localizedDescription }
        }
    }

    // A message can complete after Send, in a sheet or in the background.
    // Announce new committed IDs only. Opening the ledger never replays history.
    private func announceChanges(from old: LedgerSnapshot, to new: LedgerSnapshot) {
        guard UIAccessibility.isVoiceOverRunning, phase == .active else { return }
        let known = Set(old.purchases.map(\.id))
        let waiting = Set(old.waitingForPrice.map(\.id))
        var notes: [String] = []
        if old.currency == nil, let currency = new.currency {
            notes.append("Currency set to \(currency.code).")
        }
        for purchase in new.purchases where !known.contains(purchase.id) {
            notes.append("Saved \(purchase.item) for \(purchase.price).")
        }
        for part in new.waitingForPrice where !waiting.contains(part.id) {
            notes.append("\(part.item) still needs a price.")
        }
        if old.activeChatID == new.activeChatID, let last = new.currentChatMessages.last, last.state == .review, last.suggestionAttempt == nil,
           old.currentChatMessages.last?.id == last.id, old.currentChatMessages.last?.suggestionAttempt != nil,
           sheet == nil {
            notes.append(last.proposal != nil ? "Check the suggested expense." : "Enter the expense details manually.")
        }
        if !notes.isEmpty {
            UIAccessibility.post(notification: .announcement, argument: notes.joined(separator: " "))
        }
    }

    private func lookup(_ text: String, in snapshot: LedgerSnapshot) {
        asking = false
        let request = ChatInput(text: text, day: today, currency: snapshot.currency)
        present(.result(text, ConversationParser.lookup(request, known: snapshot.knownNames)))
    }

    private func send(_ input: ChatInput) {
        guard !sending, !ledger.isBusy, !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        inputError = nil
        typing = false
        guard let snapshot = ledger.snapshot else { return }
        if asking {
            composers.finish(input, succeeded: true)
            lookup(input.text, in: snapshot)
            return
        }
        if let offer = DaybookLanguage.offer(input) {
            showComparison(input, offer: offer)
            return
        }
        let command: LedgerSession.Change
        switch ConversationParser.journalRoute(input, known: snapshot.knownNames) {
        case .query(let query):
            composers.finish(input, succeeded: true)
            present(.result(input.text, query))
            return
        case .number:
            if snapshot.waitingForPrice.isEmpty { correctInput("Add an item name, for example Tea 180.") }
            else { priceInput = input }
            return
        case .entries(let entries):
            if let hint = ConversationParser.suggestedCurrency(input),
               let pending = snapshot.messages.currencyHint(for: snapshot.pending), pending != hint {
                correctInput("Choose the currency for your pending expenses first.")
                return
            }
            command = .saveJournal(input, entries)
        case .interpret, .review:
            command = .journalDetails(input)
        }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await ledger.apply(command)
                composers.finish(input, succeeded: true)
                if let message = ledger.snapshot?.messages.first(where: { $0.id == input.id }) {
                    if message.state == .posted {
                        selectDay(message.input.day)
                    } else {
                        openDetails(message, fromJournal: false)
                    }
                }
            } catch {
                composers.finish(input, succeeded: false)
                correctInput(error.localizedDescription)
            }
        }
    }

    private func openDetails(_ message: ChatMessage, fromJournal: Bool) {
        if let snapshot = ledger.snapshot, message.canEditDirectly(in: snapshot),
           fromJournal || message.proposal?.modelSuggested != true {
            present(.review(message))
        } else {
            navigate(to: .message(message.id))
        }
    }

    // A pending suggestion or currency choice may finish while its recovery
    // screen is open. Never replace an editor the user already started.
    private var readyForEditor: ChatMessage? {
        guard sheet == nil, case .message(let id) = page, let current = ledger.snapshot,
              let turn = current.messages.first(where: { $0.id == id }),
              turn.canEditDirectly(in: current), turn.proposal?.modelSuggested != true else { return nil }
        return turn
    }

    private var destinationDay: String { page == .day ? selectedDay ?? today : today }

    private func correctInput(_ explanation: String) {
        inputError = explanation
        typing = true
        if voiceOver { UIAccessibility.post(notification: .announcement, argument: explanation) }
    }

    private var backTitle: String {
        switch history.last {
        case .all: return "All expenses"
        case .pending: return "Pending"
        default: return EvermindApp.displayName
        }
    }

    private func back() {
        typing = false
        page = history.popLast() ?? .day
    }

    private func navigate(to next: JournalPage) {
        typing = false
        guard next != page else { return }
        if let index = history.firstIndex(of: next) {
            history.removeSubrange(index...)
        } else if case .message = page {
            // An unfinished expense remains accessible in Pending.
        } else {
            history.append(page)
        }
        page = next
    }

    private func selectDay(_ key: String) {
        typing = false
        selectedDay = key == today ? nil : key
        history.removeAll()
        page = .day
    }

    private func erase(_ command: LedgerSession.JournalChange) {
        guard !ledger.isBusy, !deletingEntries else { return }
        deletingEntries = true
        let generation = ledger.generation
        Task {
            defer { deletingEntries = false }
            guard ledger.generation == generation else { return }
            do {
                try await ledger.replaceJournal(command)
                if voiceOver {
                    UIAccessibility.post(notification: .announcement, argument: "Deleted.")
                }
            } catch { notice = error.localizedDescription }
        }
    }

    @ViewBuilder private var feedback: some View {
        if let receipt, !typing, !searching, sheet == nil, phase == .active, inputError == nil {
            JournalFeedback(receipt: receipt, undo: erase)
                .disabled(deletingEntries || ledger.isBusy)
                .task(id: receipt.id) {
                    do {
                        try await Task.sleep(for: .seconds(voiceOver ? 18 : 7))
                        if self.receipt?.id == receipt.id { self.receipt = nil }
                    } catch { /* A newer change or sheet cancelled this timer. */ }
                }
        }
    }

    private func compactTotal(_ snapshot: LedgerSnapshot) -> String? {
        guard page == .day, navigation.pastSummary(on: destinationDay),
              let totals = try? snapshot.totals(on: destinationDay), !totals.isEmpty else { return nil }
        let date = dayLabel(destinationDay, today: today)
        guard totals.count == 1, let (code, amount) = totals.first else { return date + " · Multiple currencies" }
        return date + " · " + code.code + " " + code.journalAmount(amount)
    }

    private func journal(_ current: LedgerSnapshot) -> some View {
        let id = current.activeChatID
        let input = composers.journalInput(in: current, selected: destinationDay, today: today)
        let binding = Binding(get: { composers.texts[id] ?? "" }, set: {
            inputError = nil
            composers.update($0, in: id, day: destinationDay)
        })
        return VStack(spacing: 0) {
            JournalBar(page: page, pending: current.pendingCount, compactTotal: compactTotal(current),
                       backTitle: backTitle, back: back, perform: perform)
                .overlay {
                    if typing || searching {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { typing = false; searching = false }
                            .accessibilityHidden(true)
                    }
                }
            if case .message(let messageID) = page, let turn = current.messages.first(where: { $0.id == messageID }) {
                ScrollView {
                    PendingDetails(ledger: ledger, snapshot: current, message: turn, today: today,
                                   present: present, change: change, discard: { erase(.eraseReview(turn)) }).padding(22)
                }.id(turn.id)
            } else {
                LedgerScreen(snapshot: current, page: page, today: today, selected: selectedDay ?? today,
                             canSuggest: !typing && !asking && input.text.isEmpty, focus: $typing, searchFocus: $searching,
                             highlighted: receipt?.highlighted ?? [], navigation: $navigation, perform: perform)
                    .id(page)
            }
            if let failure = ledger.backgroundFailure {
                Text(failure).font(.footnote).foregroundStyle(Color.accentColor)
            }
            if case .message = page {
                EmptyView()
            } else {
                feedback
                if let inputError {
                    Text(verbatim: inputError)
                        .font(.footnote).foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 14).onTapGesture { typing = false }
                        .accessibilityIdentifier("composerError")
                }
                JournalActions(snapshot: current, text: binding, input: input, sending: sending, entryCurrency: ledger.entryCurrency(for: input), focus: $typing,
                               destinationDay: destinationDay, moveDraft: { composers.moveDraft(in: id, to: destinationDay) },
                               submit: { send(input) }, manual: { present(.manual) }, asking: asking,
                               ask: {
                                   inputError = nil
                                   asking.toggle()
                                   typing = true
                               }, example: { lookup($0, in: current) })
                    .overlay {
                        if searching {
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture { searching = false }
                                .accessibilityHidden(true)
                        }
                    }
            }
        }
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity)
        .background(Color.conversation.ignoresSafeArea())
    }

    private func perform(_ action: JournalAction) {
        switch action {
        case .example(let text): fill(text)
        case .page(.message(let id)):
            if let message = ledger.snapshot?.messages.first(where: { $0.id == id }) {
                openDetails(message, fromJournal: true)
            }
        case .page(let next): navigate(to: next)
        case .day(let key): selectDay(key)
        case .delete(let entry):
            switch entry {
            case .currency(let draft): erase(.eraseDraft(draft))
            case .missing(_, let part): erase(.eraseEntries([], pending: [part]))
            case .review(let message): erase(.eraseReview(message))
            case .purchase(let purchase): erase(.erasePurchase(purchase))
            }
        case .change(let command): change(command)
        case .sheet(let destination): present(destination)
        }
    }

    private func showComparison(_ input: ChatInput, offer: (item: String, amount: String, quantity: String)) {
        guard let snapshot = ledger.snapshot, let currency = input.currency,
              let quantity = LedgerQuantity.parse(offer.quantity),
              let reference = LedgerPriceSeries.groups(in: snapshot).first(where: {
                  $0.id.name == ItemName.identity(offer.item) && $0.id.currency == currency && $0.id.per == quantity.per
              }) else {
            correctInput("Record \(offer.item) with a matching quantity and currency first.")
            return
        }
        let draft = PurchaseDraft(id: input.id, item: reference.latest.purchase.item, amount: offer.amount,
                                  format: input.format, paidDay: input.day, quantity: offer.quantity)
        composers.finish(input, succeeded: true)
        present(.compare(reference.latest.purchase, draft))
    }
}
