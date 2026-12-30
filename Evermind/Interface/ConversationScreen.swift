import SwiftUI

struct ConversationScreen: View {
    let ledger: LedgerSession
    @State private var composers = ChatComposers()
    @State private var historyOpen = false
    @State private var revealPending: UUID?
    @State private var sending = false
    @State private var savedCount = 0
    @State private var manual = false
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
            if let current = ledger.snapshot, !manual {
                workspace(current)
            } else if manual, ledger.snapshot != nil {
                NavigationStack {
                    LedgerScreen(ledger: ledger)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Conversation", systemImage: "chevron.backward") { manual = false }
                                    .accessibilityIdentifier("backToChat")
                            }
                        }
                }
            } else {
                LedgerScreen(ledger: ledger)
            }
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .onChange(of: ledger.snapshot) { previous, current in
            if let previous, let current {
                // One confirmation per commit, even for a whole shopping list.
                if !manual, phase == .active, current.purchases.count > previous.purchases.count {
                    savedCount += 1
                }
                announceChanges(from: previous, to: current)
            } else if current == nil {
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
                switch destination {
                case .currency: CurrencySheet(ledger: ledger)
                case .about: AboutSheet(ledger: ledger)
                case .spending: SpendingSheet(ledger: ledger, filter: todayFilter)
                case .edit(let purchase): EditSheet(ledger: ledger, purchase: purchase)
                case .source(let purchase): SourceSheet(ledger: ledger, purchase: purchase)
                case .price(let original, let part, let number):
                    PriceSheet(ledger: ledger, message: original, part: part, number: number)
                case .review(let message): MessageReviewSheet(ledger: ledger, message: message)
                }
            }
            .tint(.accentColor)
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
            conversation(current)
                .id(current.activeChatID)
                .allowsHitTesting(!historyOpen)
                .accessibilityHidden(historyOpen)
                .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { drag in
                    guard drag.startLocation.x < 24, drag.translation.width > 58,
                          abs(drag.translation.height) < 48 else { return }
                    showHistory()
                })
            if historyOpen {
                Color.black.opacity(0.28).ignoresSafeArea()
                    .onTapGesture { dismissHistory() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                ChatHistoryDrawer(snapshot: current, drafts: composers.texts,
                                  close: dismissHistory, newChat: newChat,
                                  select: { id in
                                      if id == current.activeChatID { dismissHistory() }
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
                    .onChange(of: current.pending.map(\.id)) { old, new in
                        guard current.currency == nil, new.contains(where: { !old.contains($0) }) else { return }
                        pendingChoice = true
                        if sheet == nil { showQueuedChoice() }
                    }
                ChatComposer(snapshot: current, text: text, input: input, sending: sending,
                             focus: $typing, submit: { send(input) }, manual: openLedger)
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
                                Text(dayLabel(message.input.day, today: today))
                                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.045), in: Capsule())
                                    .frame(maxWidth: .infinity)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ChatTurn(ledger: ledger, snapshot: current, message: message,
                                     payments: payments, today: today, present: present, change: change,
                                     undo: { typing = false; undoTarget = $0 },
                                     answerReady: { revealAnswer(message.id, proxy: proxy) })
                        }
                    }
                    followUp(current, payments: payments)
                    if let failure = ledger.backgroundFailure {
                        Text(failure).foregroundStyle(.red)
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
                Label(ConversationWelcome.todayQuestion, systemImage: "arrow.up.left")
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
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
        var filter = SpendingFilter(today: today)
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
        manual = true
    }

    private func showQueuedChoice() {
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
           sheet == nil, !manual, !historyOpen {
            notes.append(last.proposal != nil ? "Expense ready for review." : "Enter the expense details manually.")
        }
        if !notes.isEmpty {
            UIAccessibility.post(notification: .announcement, argument: notes.joined(separator: " "))
        }
    }

    private func send(_ input: ChatInput) {
        guard !sending, !ledger.isBusy, !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        typing = false
        sending = true
        Task {
            defer { sending = false }
            do {
                try await ledger.apply(.send(input))
                composers.finish(input, succeeded: true)
            } catch {
                composers.finish(input, succeeded: false)
                notice = error.localizedDescription
            }
        }
    }
}
