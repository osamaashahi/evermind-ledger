import SwiftUI

struct JournalScreen: View {
    let ledger: LedgerSession
    @Binding var shortcut: JournalShortcut?
    @State private var composers = ChatComposers()
    @State private var page: JournalPage = .day
    @State private var selectedDay: String?
    @State private var navigation = JournalNavigation()
    // Keep the read-only flag alongside the draft across journal rebuilds.
    @State private var asking = false
    @State private var history: [JournalPage] = []

    var body: some View {
        // Only whole-journal replacement resets the view hierarchy.
        // Deleting one record must preserve unrelated sheets and drafts.
        JournalContent(ledger: ledger, composers: $composers, page: $page,
                       selectedDay: $selectedDay, navigation: $navigation, history: $history, asking: $asking, shortcut: $shortcut)
    }
}

private struct JournalContent: View {
    let ledger: LedgerSession
    @Binding var composers: ChatComposers
    @AppStorage("daybookPeriod") private var preferredPeriod = DaybookPeriod.daily
    @State private var showingWidgetDay = false
    private var period: DaybookPeriod { showingWidgetDay ? .daily : preferredPeriod }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var page: JournalPage
    @Binding var selectedDay: String?
    @Binding var navigation: JournalNavigation
    @Binding var history: [JournalPage]
    @Binding var asking: Bool
    @Binding var shortcut: JournalShortcut?
    @Environment(JournalLock.self) private var lock
    @State private var recovery = false
    @State private var editingQuestion: String?
    @State private var selectedPrice: (partID: UUID, input: ChatInput)?
    @State private var suggestions: JournalSuggestions?
    @State private var priceInput: ChatInput?
    @State private var intentChoice: ChatInput?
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
    @State private var daybook: Daybook?
    @FocusState private var typing: Bool
    @FocusState private var searching: Bool
    @Environment(\.scenePhase) private var phase

    private var journalWithObservers: some View {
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
                    Button("Recovery help") { recovery = true }
                }
            } else {
                ProgressView("Opening \(EvermindApp.displayName)…")
            }
        }
        .background(Color.conversation.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: savedCount)
        .onChange(of: ledger.version, initial: true) { _, _ in
            suggestions = ledger.snapshot.map(JournalSuggestions.init)
            daybook = ledger.snapshot.map(Daybook.init)
        }
        .onChange(of: ledger.generation) { _, _ in reconcileDeletion() }
        .sheet(isPresented: $recovery) { JournalRecoveryHelp().modifier(PrivacyCover()) }
        .onChange(of: readyShortcut, initial: true) { _, intent in
            if let intent { openShortcut(intent) }
        }
        .task(id: receipt?.id) {
            guard let id = receipt?.id else { return }
            do {
                try await Task.sleep(for: .seconds(voiceOver ? 18 : 7))
                if receipt?.id == id { receipt = nil }
            } catch { /* Superseded by another receipt. */ }
        }
        .onChange(of: ledger.snapshot) { previous, current in
            if let previous, let current {
                if previous.purchases != current.purchases || previous.waitingForPrice != current.waitingForPrice {
                    receipt = JournalReceipt(from: previous, to: current)
                    if receipt != nil { inputError = nil }
                }
                if let selectedPrice,
                   current.messages.contains(where: { message in
                       message.parts.contains { $0.id == selectedPrice.partID && $0.operationID != nil }
                   }) {
                    composers.finish(selectedPrice.input, succeeded: true)
                    self.selectedPrice = nil
                }
                // One confirmation per commit, even for a whole shopping list.
                if phase == .active, current.purchases.count > previous.purchases.count {
                    savedCount += 1
                }
                if current.currency == nil && current.pending.contains(where: { draft in
                    !previous.pending.contains(where: { $0.id == draft.id })
                }) {
                    // A manual entry owns its own nested currency sheet.
                    if sheet?.id != "manual" {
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
        .onChange(of: preferredPeriod) { showingWidgetDay = false }
        .onChange(of: page) { _, destination in
            if destination == .day { navigation.finishPeriodVisit(today: today) }
        }
        .onChange(of: today) { _, day in
            if navigation.scope.filter.period == .day { navigation.scope.filter.day = day }
        }
        .onChange(of: phase) { _, value in
            if value == .active { today = PurchaseDay.key(Date()) }
            if value == .background {
                priceInput = nil
                intentChoice = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = PurchaseDay.key(Date())
        }
    }

    var body: some View {
        journalWithObservers
            .sheet(item: $sheet, onDismiss: {
                selectedPrice = nil
                if let text = editingQuestion {
                    editingQuestion = nil
                    asking = true
                    fill(text)
                } else { showQueuedChoice() }
            }) { destination in
                sheetContent(destination)
                    .tint(.accentColor)
                    .presentationBackground(Color.conversation)
                    .modifier(PrivacyCover())
            }
            .alert("Couldn’t finish", isPresented: Binding(
                get: { notice != nil }, set: { if !$0 { notice = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(notice ?? "") }
            .confirmationDialog("What would you like to do?", isPresented: Binding(
                get: { intentChoice != nil }, set: { if !$0 { intentChoice = nil } }
            ), titleVisibility: .visible, presenting: intentChoice) { input in
                Button("Search spending") {
                    guard let snapshot = ledger.snapshot else { return }
                    composers.finish(input, succeeded: true)
                    lookup(input.text, in: snapshot, format: input.format)
                }
                Button("Add expense") {
                    guard let snapshot = ledger.snapshot else { return }
                    let item = JournalIntent.expenseName(input, known: suggestions?.labels ?? snapshot.knownNames)
                    present(.suggestedExpense(input, item))
                }
                Button("Cancel", role: .cancel) {}
            } message: { input in
                Text(verbatim: input.text)
            }
            .confirmationDialog("Which item needs this price?", isPresented: Binding(
                get: { priceInput != nil }, set: { if !$0 { priceInput = nil } }
            ), titleVisibility: .visible, presenting: priceInput) { input in
                if let snapshot = ledger.snapshot {
                    ForEach(snapshot.waitingForPrice) { part in
                        if let entry = snapshot.messages.first(where: { $0.id == part.messageID }) {
                            Button(priceLabel(part, entry: entry, snapshot: snapshot)) {
                                selectedPrice = (part.id, input)
                                present(.price(entry, part, input))
                            }
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    @ViewBuilder private func sheetContent(_ destination: ConversationSheet) -> some View {
        if ledger.snapshot != nil {
            switch destination {
            case .manual:
                DaybookExpenseSheet(ledger: ledger, day: page == .day ? selectedDay : nil)
            case .suggestedExpense(let input, let item):
                DaybookExpenseSheet(ledger: ledger, day: JournalIntent.expenseDay(input, today: today), suggestedItem: item) {
                    composers.finish(input, succeeded: true)
                }
            case .result(let text, let query):
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        DaybookSheetTitle(title: "Answer", editQuestion:
                            query.metric == .clarify || SpendingFilter(question: query) == nil ? nil : { edit(text) })
                        SpendingResult(ledger: ledger, query: query, question: text, showExpenses: showExpenses) { edit(text) }
                    }.padding(20)
                }
            case .dates: JournalCalendar(period: period, selected: selectedDay ?? today, today: today) { sheet = nil; perform(.day($0)) }
            case .history(let purchase): PriceHistory(ledger: ledger, purchase: purchase)
            case .compare(let purchase, let offer, let readOnly):
                ComparePrice(ledger: ledger, purchase: purchase, offer: offer, readOnly: readOnly)
            case let .trends(scope, preferred, month):
                if let snapshot = ledger.snapshot,
                   let currency = preferred ?? snapshot.currency ?? snapshot.purchases.first?.currency ?? ledger.entryCurrency() {
                    TrendsView(snapshot: snapshot, currency: currency, initialScope: scope, initialMonth: month)
                } else {
                    VStack {
                        DaybookSheetTitle(title: "Trends")
                        Text("Choose a currency and save an expense to see spending trends.")
                        Spacer()
                    }.padding(20)
                }
            case .items:
                ItemPicker(filter: $navigation.scope.filter, snapshot: ledger.snapshot)
            case .currency: CurrencySheet(ledger: ledger)
            case .about: AboutSheet(ledger: ledger)
            case .edit(let purchase): DaybookExpenseSheet(ledger: ledger, purchase: purchase)
            case .price(let original, let part, let number):
                PendingPriceFlow(ledger: ledger, message: original, part: part, number: number,
                                 batch: page == .pending)
            case .review(let message): MessageReviewSheet(ledger: ledger, message: message)
            }
        }
    }

    private func reconcileDeletion() {
        guard let snapshot = ledger.snapshot else { return }
        receipt = nil
        if case .message(let id) = page, !snapshot.messages.contains(where: { $0.id == id }) {
            back()
        }
        switch sheet {
        case .edit(let item) where !snapshot.purchases.contains(item):
            sheet = nil
        case .price(_, let part, _) where !snapshot.waitingForPrice.contains(where: { $0.id == part.id }):
            sheet = nil
        case .review(let original) where !snapshot.messages.contains(where: { $0.id == original.id }):
            sheet = nil
        default: break
        }
    }

    private var readyShortcut: JournalShortcut? {
        guard !lock.locked, phase == .active, ledger.snapshot != nil, !sending else { return nil }
        return shortcut
    }

    private func openShortcut(_ intent: JournalShortcut) {
        shortcut = nil
        // A link is navigation only. Never displace an editor or submit an existing draft.
        guard sheet == nil, priceInput == nil, intentChoice == nil, let current = ledger.snapshot else { return }
        searching = false
        let now = PurchaseDay.key(.now)
        today = now
        switch intent {
        case .new:
            selectDay(now)
            present(.manual)
        case .today:
            showingWidgetDay = true
            selectDay(now)
        case .ask:
            if case .message = page { back() }
            guard (composers.texts[current.activeChatID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                correctInput("Finish your draft before opening Ask.")
                return
            }
            composers.update("", in: current.activeChatID)
            selectDay(now)
            inputError = nil
            asking = true
            typing = true
        }
    }

    private func priceLabel(_ part: ChatPart, entry: ChatMessage, snapshot: LedgerSnapshot) -> String {
        let day = part.paidDay ?? entry.input.day
        var pieces = [part.item, part.variety ?? "", localizedQuantity(part.quantity), part.shop ?? "", dayLabel(day, today: today)]
        let matches = snapshot.waitingForPrice.filter { $0.item == part.item && $0.quantity == part.quantity }
        if matches.count > 1 {
            if let ms = entry.receivedMS {
                pieces.append(Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .omitted, time: .shortened))
            }
            if let index = matches.firstIndex(of: part) { pieces.append("#\(index + 1)") }
        }
        return pieces.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func edit(_ question: String) {
        editingQuestion = question
        sheet = nil
    }

    private func fill(_ example: String) {
        guard !sending, let id = ledger.snapshot?.activeChatID else { return }
        composers.update(example, in: id, day: destinationDay)
        typing = true
    }

    private func showExpenses(_ scope: Daybook.Scope) {
        sheet = nil
        navigation.scope = scope
        navigation.matchPosition = nil
        navigate(to: .all)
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
        guard UIAccessibility.isVoiceOverRunning, phase == .active, !lock.locked else { return }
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

    private func lookup(_ text: String, in snapshot: LedgerSnapshot, format: AmountFormat = AmountFormat()) {
        asking = false
        let request = ChatInput(text: text, day: today, format: format, currency: snapshot.currency)
        present(.result(text, JournalIntent.lookup(request, known: suggestions?.labels ?? snapshot.knownNames)))
    }

    private func send(_ input: ChatInput) {
        guard !sending, !ledger.isBusy, !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        inputError = nil
        guard let snapshot = ledger.snapshot else { return }
        // Resolve intent before starting any durable capture. A cancelled
        // choice leaves the original composer text and purchase day intact.
        let known = suggestions?.labels ?? snapshot.knownNames
        let intent = asking ? JournalIntent.question : JournalIntent.resolve(input, known: known)
        let offer = DaybookLanguage.offer(input)
        if intent == .ambiguous {
            typing = false
            intentChoice = input
            return
        }
        if intent == .question && offer == nil {
            composers.finish(input, succeeded: true)
            lookup(input.text, in: snapshot, format: input.format)
            return
        }
        if input.format.hasAmbiguousGrouping(in: input.text) {
            correctInput("Check the amount. Use 0\(input.format.decimalSeparator)50 for half, or 500 for five hundred.")
            return
        }
        if ConversationParser.hasMixedCurrencies(input) {
            correctInput("Enter one currency at a time.")
            return
        } else if let currency = input.currency, let hint = ConversationParser.explicitCurrency(input),
                  currency.code != hint.code {
            correctInput("This says \(hint.code). Your default is \(currency.code). Correct the code or change currency in Settings.")
            return
        }
        if let hint = input.currencyHint,
           let pending = snapshot.messages.currencyHint(for: snapshot.pending), pending != hint {
            correctInput("Choose the currency for your pending expenses first.")
            return
        }
        if let offer {
            showComparison(input, offer: offer)
            return
        }
        let command: LedgerSession.Change
        switch ConversationParser.journalRoute(input, known: snapshot.knownNames) {
        case .query:
            // A malformed purchase list can look like a question. Keep every
            // row editable instead of capturing it or dropping a bad fragment.
            correctInput("Check each item and amount, then try again.")
            return
        case .number:
            if snapshot.waitingForPrice.isEmpty { correctInput("Add an item name, for example Tea 180.") }
            else { typing = false; priceInput = input }
            return
        case .entries(let entries):
            command = .saveJournal(input, entries)
        case .interpret, .review:
            command = .journalDetails(input)
        }
        submit(command, input: input)
    }

    private func submit(_ command: LedgerSession.Change, input: ChatInput) {
        typing = false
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
        receipt = nil
        typing = false
        page = history.popLast() ?? .day
    }

    private func navigate(to next: JournalPage) {
        typing = false
        guard next != page else { return }
        receipt = nil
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
            JournalFeedback(receipt: receipt, viewDay: viewDayAction(receipt), undo: erase)
                .disabled(deletingEntries || ledger.isBusy)
        }
    }

    private func viewDayAction(_ receipt: JournalReceipt) -> (() -> Void)? {
        let dates: Set<String>
        switch receipt.event {
        case .saved(let items, let pending):
            let messages = ledger.snapshot?.messages ?? []
            dates = Set(items.map(\.paidDay) + pending.compactMap { part in
                part.paidDay ?? messages.first(where: { $0.id == part.messageID })?.input.day
            })
        case .confirmed(let items): dates = Set(items.map(\.paidDay))
        case .updated(let item): dates = [item.paidDay]
        }
        guard dates.count == 1, let day = dates.first, day != destinationDay else { return nil }
        return { selectDay(day) }
    }

    private func compactTotal(_ index: Daybook) -> (label: String, scope: Daybook.Scope)? {
        guard page == .day, navigation.pastSummary(on: destinationDay) else { return nil }
        let window = period.window(in: index, selected: destinationDay)
        guard let totals = window.summary.totals, !totals.isEmpty else { return nil }
        let scope = window.expenseScope(today: today)
        let date = period == .daily ? dayLabel(destinationDay, today: today) : period.rawValue
        guard totals.count == 1, let code = totals.keys.first, let amount = totals[code] else {
            return (date + " · Multiple currencies", scope)
        }
        return (date + " · " + code.code + " " + code.journalAmount(amount), scope)
    }

    private func journal(_ current: LedgerSnapshot) -> some View {
        let id = current.activeChatID
        let index = daybook ?? Daybook(current)
        let input = composers.journalInput(in: current, selected: destinationDay, today: today)
        let matches = typing && !asking
            ? suggestions?.composerMatches(input.text, format: input.format) ?? [] : []
        let binding = Binding(get: { composers.texts[id] ?? "" }, set: {
            // UIKit may echo the same value when editing focus changes.
            if $0 != composers.texts[id] { inputError = nil }
            composers.update($0, in: id, day: destinationDay)
        })
        return VStack(spacing: 0) {
            JournalBar(page: page, period: period, selected: destinationDay, today: today,
                       pending: current.pendingCount, compactTotal: compactTotal(index),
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
                LedgerScreen(ledger: ledger, period: period, index: index, snapshot: current, entryCurrency: ledger.entryCurrency(), page: page, today: today, selected: selectedDay ?? today,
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
                    Button { typing = false } label: {
                        Text(verbatim: inputError)
                            .font(.footnote).foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 14)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Dismiss the keyboard")
                    .accessibilityIdentifier("composerError")
                }
                if page == .day || !input.text.isEmpty || asking {
                    JournalActions(snapshot: current, text: binding, input: input, sending: sending, entryCurrency: ledger.entryCurrency(for: input), focus: $typing,
                                   today: today, destinationDay: destinationDay, showDate: period != .daily, moveDraft: { composers.moveDraft(in: id, to: destinationDay) },
                                   submit: { send(input) }, manual: { present(.manual) }, asking: asking,
                                   ask: {
                                       inputError = nil
                                       asking.toggle()
                                       typing = true
                                   }, example: { lookup($0, in: current) })
                        .toolbar {
                            if !matches.isEmpty, let suggestions {
                                ToolbarItem(placement: .keyboard) {
                                    JournalSuggestionsBar(matches: matches) {
                                        fill(suggestions.completing(binding.wrappedValue, with: $0, format: input.format))
                                    }
                                }
                            }
                        }
                        .overlay {
                            if searching {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { searching = false }
                                    .accessibilityHidden(true)
                            }
                        }
                }
            }
        }
        .frame(maxWidth: 660)
        .modifier(SundialMenu(index: index, selected: selectedDay ?? today, today: today,
                              period: period, page: page, perform: perform))
        .frame(maxWidth: .infinity)
        .background(Color.conversation.ignoresSafeArea())
    }

    private func perform(_ action: JournalAction) {
        switch action {
        case .inspect(let key, let view):
            if key != destinationDay { receipt = nil }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                showingWidgetDay = false
                preferredPeriod = view
                selectDay(key)
            }
        case .expenses(let scope):
            navigation.beginPeriodVisit()
            showExpenses(scope)
        case .example(let text): fill(text)
        case .page(.message(let id)):
            if let message = ledger.snapshot?.messages.first(where: { $0.id == id }) {
                openDetails(message, fromJournal: true)
            }
        case .page(let next): navigate(to: next)
        case .day(let key):
            if key != destinationDay { receipt = nil }
            selectDay(key)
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

    private func showComparison(_ input: ChatInput, offer: DaybookLanguage.Offer) {
        guard let snapshot = ledger.snapshot, let currency = input.currency,
              let quantity = LedgerQuantity.parse(offer.quantity),
              let reference = LedgerPriceSeries.groups(in: snapshot).first(where: {
                  $0.id.name == ItemName.identity(offer.item) && $0.id.currency == currency &&
                      $0.id.per == quantity.per && $0.id.variety == offer.variety.map(ItemName.key)
              }) else {
            correctInput("No matching price for \(offer.item). Check the variety, unit and currency in the expense history.")
            return
        }
        let draft = PurchaseDraft(id: input.id, item: reference.latest.purchase.item, amount: offer.amount,
                                  format: input.format, paidDay: input.day, quantity: offer.quantity, variety: offer.variety)
        composers.finish(input, succeeded: true)
        present(.compare(reference.latest.purchase, draft, readOnly: asking))
        asking = false
    }
}
