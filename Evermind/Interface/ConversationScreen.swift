import SwiftUI

struct ConversationScreen: View {
    let ledger: LedgerSession
    @State private var text = ""
    @State private var failed: ChatInput?
    @State private var sending = false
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
                conversation(current)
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
        .onChange(of: ledger.snapshot) { previous, current in
            if let previous, let current {
                announceChanges(from: previous, to: current)
            } else if current == nil {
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

    private func conversation(_ current: LedgerSnapshot) -> some View {
        let payments = Dictionary(uniqueKeysWithValues: current.purchases.map { ($0.id, $0) })
        let input = failed ?? ChatInput(text: text, day: today, currency: current.currency)
        return ScrollViewReader { proxy in
            VStack(spacing: 0) {
                ConversationHeader(snapshot: current, today: today, typing: typing, openLedger: openLedger,
                                   about: { present(.about) }, spending: { present(.spending) },
                                   pending: { goToPending(current, proxy: proxy) })
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 19) {
                        if current.messages.isEmpty {
                            ConversationWelcome(showExamples: text.isEmpty && !sending, fill: fill)
                        }
                        ForEach(current.messages) { message in
                            ChatTurn(ledger: ledger, snapshot: current, message: message,
                                     payments: payments, today: today, present: present, change: change,
                                     undo: { typing = false; undoTarget = $0 },
                                     answerReady: { revealAnswer(message.id, proxy: proxy) })
                                .id(message.id)
                        }
                        followUp(current, payments: payments)
                        if let failure = ledger.backgroundFailure {
                            Text(failure).foregroundStyle(.red)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 18).padding(.top, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { if !current.messages.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: current.messages.last?.id) { _, id in
                    awaitingAnswer = current.messages.last?.query == nil ? nil : id
                    scrollToEnd(proxy)
                }
                .onChange(of: current.messages.last?.suggestionAttempt) { old, new in
                    if old != nil, new == nil, !typing, sheet == nil { scrollToEnd(proxy) }
                }
                .onChange(of: typing) { _, value in if value { scrollToEnd(proxy) } }
                .onChange(of: current.pending.map(\.id)) { old, new in
                    guard current.currency == nil, new.contains(where: { !old.contains($0) }) else { return }
                    pendingChoice = true
                    if sheet == nil { showQueuedChoice() }
                }
                ChatComposer(snapshot: current, text: $text, input: input, sending: sending,
                             focus: $typing, submit: { send(input) }, manual: openLedger)
                    .onChange(of: text) { _, updated in
                        if failed?.text != updated { failed = nil }
                    }
            }
            .background(Color.conversation.ignoresSafeArea())
        }
    }

    // Offer one way to ask a question until the person has tried it.
    @ViewBuilder private func followUp(_ current: LedgerSnapshot, payments: [UUID: Purchase]) -> some View {
        if text.isEmpty, !typing, !sending, let last = current.messages.last, last.state == .posted,
           last.parts.contains(where: { $0.operationID.flatMap { payments[$0] } != nil }),
           current.pendingCount == 0, !current.messages.contains(where: { $0.query != nil }) {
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

    // The first answer arrives after its question. Reveal it once so later
    // refreshes of old answers never take the reader away from their place.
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
        guard text.isEmpty, !sending else { return }
        text = example
        typing = true
    }

    private func goToPending(_ snapshot: LedgerSnapshot, proxy: ScrollViewProxy) {
        typing = false
        awaitingAnswer = nil
        let drafts = Set(snapshot.pending.map(\.id))
        if let oldest = snapshot.messages.first(where: { message in
            message.unfinished || message.parts.contains { $0.needsPrice || $0.operationID.map(drafts.contains) == true }
        }) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                proxy.scrollTo(oldest.id, anchor: .top)
            }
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
        if let last = new.messages.last, last.state == .review, last.suggestionAttempt == nil,
           old.messages.last?.id == last.id, old.messages.last?.suggestionAttempt != nil,
           sheet == nil, !manual {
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
                if text == input.text { text = "" }
                failed = nil
            } catch {
                if text == input.text { failed = input }
                notice = error.localizedDescription
            }
        }
    }
}
