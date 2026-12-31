import SwiftUI

struct ConversationScreen: View {
    let ledger: LedgerSession
    @State private var composers = ChatComposers()
    @State private var historyOpen = false
    @State private var revealPending: UUID?
    @State private var sending = false
    @State private var savedCount = 0
    @State private var page: JournalPage = .day
    @State private var selectedDay: String?
    @State private var exampleAfterDismiss: String?
    @State private var sheet: ConversationSheet?
    @State private var pendingChoice = false
    @State private var awaitingAnswer: UUID?
    @State private var undoTarget: Purchase?
    @State private var notice: String?
    @State private var today = PurchaseDay.key(Date())
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let current = ledger.snapshot {
                workspace(current)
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
                   [.posted, .discarded, .linked].contains(message.state) {
                    selectedDay = message.input.day == today ? nil : message.input.day
                    page = .day
                }
                announceChanges(from: previous, to: current)
            } else if current == nil {
                page = .day
                selectedDay = nil
                notice = nil
                typing = false
                exampleAfterDismiss = nil
                composers = ChatComposers()
                historyOpen = false
                revealPending = nil
                awaitingAnswer = nil
                sheet = nil
                undoTarget = nil
                pendingChoice = false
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
                    case .recent: DaybookQuestions(snapshot: current, recent: true, select: fromPanel)
                    case .ask: DaybookQuestions(snapshot: current, recent: false, select: fromPanel)
                    case .dates: JournalCalendar(selected: selectedDay ?? today) { fromPanel(.day($0)) }
                    case .book: PriceBook(ledger: ledger)
                    case .compare(let purchase, let offer):
                        ComparePrice(ledger: ledger, purchase: purchase, offer: offer)
                    case .allSpending: SpendingSheet(ledger: ledger)
                    case .currency: CurrencySheet(ledger: ledger)
                    case .about: AboutSheet(ledger: ledger)
                    case .spending: SpendingSheet(ledger: ledger, filter: todayFilter)
                    case .edit(let purchase): DaybookExpenseSheet(ledger: ledger, purchase: purchase)
                    case .source(let purchase): SourceSheet(ledger: ledger, purchase: purchase)
                    case .price(let original, let part, let number):
                        PriceSheet(ledger: ledger, message: original, part: part, number: number)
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
        .confirmationDialog("Undo this expense?", isPresented: Binding(
            get: { undoTarget != nil }, set: { if !$0 { undoTarget = nil } }
        ), titleVisibility: .visible, presenting: undoTarget) { purchase in
            Button("Undo expense", role: .destructive) { change(.undo(purchase, UUID())) }
            Button("Cancel", role: .cancel) {}
        } message: { purchase in
            Text("\(purchase.item) · \(purchase.price) will leave spending. Its history will be kept.")
        }
    }

    private func workspace(_ current: LedgerSnapshot) -> some View {
        ZStack(alignment: .leading) {
            Group {
                if page == .chat { conversation(current) }
                else { journal(current) }
            }
                .id(current.activeChatID)
                .allowsHitTesting(!historyOpen)
                .accessibilityHidden(historyOpen)
                .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { drag in
                    guard drag.startLocation.x < 24, drag.translation.width > 58,
                          abs(drag.translation.height) < 48 else { return }
                    showHistory()
                })
            if historyOpen {
                Color.black.opacity(0.38).ignoresSafeArea()
                    .onTapGesture { dismissHistory() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                ChatHistoryDrawer(snapshot: current, drafts: composers.texts,
                                  close: dismissHistory, newChat: newChat,
                                  select: { id in
                                      if id == current.activeChatID { page = .chat; dismissHistory() }
                                      else { switchChat(.selectChat(id)) }
                                  },
                                  rename: { change(.renameChat($0, $1)) },
                                  about: {
                                      dismissHistory()
                                      present(.about)
                                  })
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
        }
    }

    private func conversation(_ current: LedgerSnapshot) -> some View {
        let id = current.activeChatID
        let messages = current.currentChatMessages
        let input = composers.input(in: id, day: today, currency: current.currency)
        let text = Binding(get: { composers.texts[id] ?? "" }, set: { composers.update($0, in: id) })
        return ScrollViewReader { proxy in
            VStack(spacing: 0) {
                ConversationHeader(snapshot: current, today: today, typing: typing,
                                   showHistory: showHistory, newChat: newChat,
                                   openLedger: openLedger, spending: { present(.spending) },
                                   pending: { goToPending(current, proxy: proxy) })
                transcript(current, messages: messages, proxy: proxy)
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear {
                        if let target = revealPending, messages.contains(where: { $0.id == target }) {
                            proxy.scrollTo(target, anchor: .top)
                            revealPending = nil
                        } else if !messages.isEmpty {
                            proxy.scrollTo("end", anchor: .bottom)
                        }
                    }
                    .onChange(of: messages.last?.id) { _, last in
                        awaitingAnswer = messages.last?.query == nil ? nil : last
                        scrollToEnd(proxy)
                    }
                    .onChange(of: messages.last?.suggestionAttempt) { old, new in
                        if old != nil, new == nil, !typing, sheet == nil { scrollToEnd(proxy) }
                    }
                    .onChange(of: typing) { _, value in if value { scrollToEnd(proxy) } }
                ChatComposer(snapshot: current, text: text, input: input, sending: sending,
                             focus: $typing, submit: { send(input) }, manual: { present(.manual) },
                             ask: { present(.ask) })
            }
            .background(Color.chatCanvas.ignoresSafeArea())
        }
    }

    private func transcript(_ current: LedgerSnapshot, messages: [ChatMessage],
                            proxy: ScrollViewProxy) -> some View {
        let payments = Dictionary(uniqueKeysWithValues: current.purchases.map { ($0.id, $0) })
        return GeometryReader { area in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if messages.isEmpty {
                        ConversationWelcome(showExamples: text.isEmpty && !sending, fill: fill)
                            .frame(minHeight: max(0, area.size.height - 54))
                    }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        VStack(alignment: .leading, spacing: 14) {
                            if index == 0 || messages[index - 1].input.day != message.input.day {
                                HStack(spacing: 12) {
                                    Rectangle().fill(Color.journalRule).frame(height: 1)
                                    Text(dayLabel(message.input.day, today: today))
                                        .font(.journalMeta(.caption)).tracking(0.8).textCase(.uppercase)
                                        .foregroundStyle(Color.journalMuted)
                                        .layoutPriority(1)
                                        .accessibilityAddTraits(.isHeader)
                                    Rectangle().fill(Color.journalRule).frame(height: 1)
                                }
                            }
                            ChatTurn(ledger: ledger, snapshot: current, message: message,
                                     payments: payments, today: today, present: present, change: change,
                                     undo: { typing = false; undoTarget = $0 },
                                     answerReady: { revealAnswer(message.id, proxy: proxy) })
                        }
                    }
                    followUp(current, payments: payments)
                    if let failure = ledger.backgroundFailure {
                        Text(failure).foregroundStyle(Color.accentColor)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 14).padding(.top, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var text: String {
        guard let id = ledger.snapshot?.activeChatID else { return "" }
        return composers.texts[id] ?? ""
    }

    private func showHistory() {
        guard !sending else { return }
        typing = false
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { historyOpen = true }
    }

    private func dismissHistory() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { historyOpen = false }
    }

    private func newChat() {
        switchChat(.newChat(keepingDrafts: Set(composers.texts.keys)))
    }

    private func switchChat(_ action: LedgerSession.Change, pending: UUID? = nil) {
        guard !sending, !ledger.isBusy else { return }
        typing = false
        awaitingAnswer = nil
        revealPending = pending
        Task {
            do {
                try await ledger.apply(action)
                page = .chat
                dismissHistory()
            } catch {
                revealPending = nil
                notice = error.localizedDescription
            }
        }
    }

    // Offer one way to ask a question until the person has tried it.
    @ViewBuilder private func followUp(_ current: LedgerSnapshot, payments: [UUID: Purchase]) -> some View {
        if text.isEmpty, !typing, !sending, let last = current.currentChatMessages.last, last.state == .posted,
           last.parts.contains(where: { $0.operationID.flatMap { payments[$0] } != nil }),
           !current.currentChatMessages.contains(where: { $0.unfinished || $0.query != nil || $0.parts.contains(where: \.needsPrice) }) {
            Button { fill(ConversationWelcome.todayQuestion) } label: {
                HStack(spacing: 7) {
                    Text(ConversationWelcome.todayQuestion)
                        .font(.journalItalic(.body)).foregroundStyle(Color.journalBody)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "arrow.up.right").font(.footnote).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint("Copy to the message field")
            .accessibilityIdentifier("followUpToday")
        }
    }

    // Reveal the newly loaded answer once. Reading an older answer never
    // moves the person away from their place in the transcript.
    private func revealAnswer(_ id: UUID, proxy: ScrollViewProxy) {
        guard awaitingAnswer == id else { return }
        awaitingAnswer = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            proxy.scrollTo(id, anchor: .top)
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            proxy.scrollTo("end", anchor: .bottom)
        }
    }

    private var todayFilter: SpendingFilter {
        var filter = SpendingFilter(today: page == .day ? (selectedDay ?? today) : today)
        filter.period = .day
        return filter
    }

    private func fill(_ example: String) {
        guard text.isEmpty, !sending, let id = ledger.snapshot?.activeChatID else { return }
        composers.update(example, in: id)
        typing = true
    }

    private func goToPending(_ snapshot: LedgerSnapshot, proxy: ScrollViewProxy) {
        typing = false
        awaitingAnswer = nil
        let drafts = Set(snapshot.pending.map(\.id))
        if let oldest = snapshot.currentChatMessages.first(where: { $0.pendingCount(in: drafts) > 0 }) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                proxy.scrollTo(oldest.id, anchor: .top)
            }
        } else if let remote = snapshot.messages.first(where: { $0.pendingCount(in: drafts) > 0 }) {
            switchChat(.selectChat(remote.input.chatID), pending: remote.id)
        } else { openLedger() }
    }

    private func openLedger() {
        typing = false
        page = .day
    }

    private func showQueuedChoice() {
        if let example = exampleAfterDismiss {
            exampleAfterDismiss = nil
            fill(example)
        }
        guard pendingChoice else { return }
        pendingChoice = false
        guard ledger.snapshot?.currency == nil, ledger.snapshot?.pending.isEmpty == false else { return }
        present(.currency)
    }

    private func present(_ destination: ConversationSheet) {
        typing = false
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
           sheet == nil, !historyOpen {
            notes.append(last.proposal != nil ? "Expense ready for review." : "Enter the expense details manually.")
        }
        if !notes.isEmpty {
            UIAccessibility.post(notification: .announcement, argument: notes.joined(separator: " "))
        }
    }

    private func send(_ input: ChatInput) {
        guard !sending, !ledger.isBusy, !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        typing = false
        if let offer = DaybookLanguage.offer(input) {
            showComparison(input, offer: offer)
            return
        }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await ledger.apply(.send(input))
                composers.finish(input, succeeded: true)
                if page != .chat, let message = ledger.snapshot?.messages.first(where: { $0.id == input.id }) {
                    if message.state == .posted {
                        selectedDay = message.input.day == today ? nil : message.input.day
                        page = .day
                    } else {
                        page = .message(message.id)
                    }
                }
            } catch {
                composers.finish(input, succeeded: false)
                notice = error.localizedDescription
            }
        }
    }

    // A backdated entry follows the visible day. Relative questions keep the
    // real civil date as their reference, even while browsing older entries.
    private func journalInput(in snapshot: LedgerSnapshot) -> ChatInput {
        let id = snapshot.activeChatID
        let input = composers.input(in: id, day: today, currency: snapshot.currency)
        guard page == .day, let day = selectedDay, day != today else { return input }
        let recent = snapshot.currentChatMessages.suffix(2)
        let route = ConversationParser.route(input, known: snapshot.knownNames,
                                             previous: recent.last?.query, earlier: recent.dropLast().last?.query)
        if case .query = route { return input }
        if DaybookLanguage.offer(input) != nil { return input }
        return composers.input(in: id, day: day, currency: snapshot.currency)
    }

    private func journal(_ current: LedgerSnapshot) -> some View {
        let id = current.activeChatID
        let input = journalInput(in: current)
        let binding = Binding(get: { composers.texts[id] ?? "" }, set: { composers.update($0, in: id) })
        return VStack(spacing: 0) {
            JournalBar(page: page, pending: current.pendingCount, perform: perform)
            if case .message(let messageID) = page, let turn = current.messages.first(where: { $0.id == messageID }) {
                singleTurn(turn, in: current).id(turn.id)
            } else {
                LedgerScreen(snapshot: current, page: page, today: today, selected: selectedDay ?? today,
                             canSuggest: input.text.isEmpty && !typing, perform: perform)
                    .id(page)
            }
            if let failure = ledger.backgroundFailure {
                Text(failure).font(.footnote).foregroundStyle(Color.accentColor)
            }
            ChatComposer(snapshot: current, text: binding, input: input, sending: sending, focus: $typing,
                         submit: { send(input) }, manual: { present(.manual) }, ask: { present(.ask) })
        }
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity)
        .background(Color.conversation.ignoresSafeArea())
    }

    private func singleTurn(_ message: ChatMessage, in current: LedgerSnapshot) -> some View {
        ScrollView {
            if let query = message.query {
                VStack(alignment: .leading, spacing: 14) {
                    ChatAnswer(ledger: ledger, messageID: message.id, query: query, answerReady: {},
                               question: message.input.text)
                    if message.id == current.currentChatMessages.last?.id, text.isEmpty, query.metric != .clarify {
                        followUpOptions
                    } else if message.id != current.currentChatMessages.last?.id {
                        Text("Saved answer. New questions use your current conversation.")
                            .font(.footnote).foregroundStyle(Color.journalMuted)
                    }
                }
                .padding(.horizontal, 17).padding(.vertical, 8)
            } else {
                ChatTurn(ledger: ledger, snapshot: current, message: message,
                         payments: Dictionary(uniqueKeysWithValues: current.purchases.map { ($0.id, $0) }),
                         today: today, present: present, change: change,
                         undo: { typing = false; undoTarget = $0 }, answerReady: {})
                    .padding(18)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var followUpOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(["And last week?", "How many times?", "Show those purchases"], id: \.self) { prompt in
                    Button { fill(prompt) } label: {
                        Text(verbatim: prompt)
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.daybookInk)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 7))
                            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.journalRule) }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
            }
        }
    }

    private func fromPanel(_ action: JournalAction) {
        sheet = nil
        if case .example(let value) = action { exampleAfterDismiss = value }
        else { perform(action) }
    }

    private func perform(_ action: JournalAction) {
        switch action {
        case .example(let text): fill(text)
        case .page(let next):
            typing = false
            page = next
        case .day(let key):
            typing = false
            selectedDay = key == today ? nil : key
            page = .day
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
            notice = "Record a purchase of \(offer.item) with a matching quantity and currency first."
            return
        }
        let draft = PurchaseDraft(id: input.id, item: reference.latest.purchase.item, amount: offer.amount,
                                  format: input.format, paidDay: input.day, quantity: offer.quantity)
        composers.finish(input, succeeded: true)
        present(.compare(reference.latest.purchase, draft))
    }
}
