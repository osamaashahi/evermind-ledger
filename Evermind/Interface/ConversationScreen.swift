import SwiftUI

struct ConversationScreen: View {
    let ledger: LedgerSession
    @State private var text = ""
    @State private var failed: ChatInput?
    @State private var sending = false
    @State private var manual = false
    @State private var sheet: ConversationSheet?
    @State private var pendingChoice = false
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
        .onChange(of: ledger.snapshot == nil) { _, empty in
            if empty {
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
                case .spending: SpendingSheet(ledger: ledger)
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
                header(current, proxy: proxy)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 19) {
                        if current.messages.isEmpty { welcome }
                        ForEach(current.messages) { message in
                            ChatTurn(ledger: ledger, snapshot: current, message: message,
                                     payments: payments, today: today, present: present, change: change,
                                     undo: { typing = false; undoTarget = $0 })
                                .id(message.id)
                        }
                        if let failure = ledger.backgroundFailure {
                            Text(failure).foregroundStyle(.red)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 18).padding(.top, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { if !current.messages.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: current.messages.last?.id) { _, _ in scrollToEnd(proxy) }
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
            .background(Color.page.ignoresSafeArea())
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            proxy.scrollTo("end", anchor: .bottom)
        }
    }

    private func header(_ snapshot: LedgerSnapshot, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Wordmark()
                Spacer()
                Button(action: openLedger) {
                    Image(systemName: "book.closed").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Open manual ledger")
                .accessibilityIdentifier("openLedger")
                Button { present(.about) } label: {
                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel("About this ledger")
            }
            .font(.title3)
            HStack(alignment: .bottom) {
                Button { present(.spending) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Spent today", systemImage: "chart.bar.fill")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.mist)
                        if let totals = try? snapshot.totals(on: today) {
                            if totals.isEmpty {
                                Text(snapshot.currency.map { "\($0.code) \($0.formatted(0))" } ?? "0")
                            }
                            ForEach(totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
                                if let value = totals[currency] {
                                    Text("\(currency.code) \(currency.formatted(value))")
                                }
                            }
                        } else { Text("Total unavailable").font(.headline) }
                    }
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit().multilineTextAlignment(.leading)
                }
                .accessibilityHint("Check spending by item and date")
                .accessibilityIdentifier("chatToday")
                Spacer()
                if snapshot.pendingCount > 0 {
                    Button { goToPending(snapshot, proxy: proxy) } label: {
                        Text("\(snapshot.pendingCount) pending")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.pine)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.nectar, in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("chatPendingCount")
                }
            }
            .padding(.trailing, 6)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.leading, 20).padding(.trailing, 12).padding(.bottom, 17)
        .background { Landscape().ignoresSafeArea(edges: .top) }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What did you buy?")
                .font(.system(.title2, design: .rounded, weight: .bold))
            Text("Type an item and its price. Use a question mark if you need to add the price later.")
                .foregroundStyle(.secondary)
            example("Milk 200, Bread ?", symbol: "basket")
            Divider()
            example("How much did I spend today?", symbol: "calendar")
        }
        .padding(20)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 24))
    }

    private func example(_ value: String, symbol: String) -> some View {
        Button {
            text = value
            typing = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                Text(value).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "arrow.up.left").font(.footnote.bold())
            }
            .frame(minHeight: 44)
        }
        .accessibilityHint("Copy to the message field")
    }

    private func goToPending(_ snapshot: LedgerSnapshot, proxy: ScrollViewProxy) {
        typing = false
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
                if let current = ledger.snapshot, let response = current.messages.last(where: { $0.id == input.id }) {
                    let saved = response.parts.compactMap { part in
                        current.purchases.first(where: { $0.id == part.operationID })?.price
                    }
                    var notes = saved.map { "Saved \($0)." }
                    if response.parts.contains(where: \.needsPrice) { notes.append("A price is still needed.") }
                    if !notes.isEmpty {
                        UIAccessibility.post(notification: .announcement, argument: notes.joined(separator: " "))
                    }
                }
            } catch {
                if text == input.text { failed = input }
                notice = error.localizedDescription
            }
        }
    }
}
