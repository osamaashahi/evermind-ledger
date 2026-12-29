import SwiftUI

struct LedgerScreen: View {
    let ledger: LedgerSession
    @State private var route: Route?
    @State private var undoTarget: Purchase?
    @State private var notice: String?
    @State private var input = EntryFields()
    @State private var today = PurchaseDay.key(Date())
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: EntryField?

    private enum Route: Identifiable {
        case currency, about, spending, edit(Purchase)

        var id: String {
            switch self {
            case .currency: return "currency"
            case .about: return "about"
            case .spending: return "spending"
            case .edit(let record): return record.id.uuidString
            }
        }
    }

    var body: some View {
        Group {
            if let snapshot = ledger.snapshot {
                content(snapshot)
            } else if let message = ledger.unavailable {
                ContentUnavailableView {
                    Label("Ledger unavailable", systemImage: "lock")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await ledger.load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Opening ledger…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshDay()
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { refreshDay() }
        }
        .onChange(of: ledger.snapshot == nil) { _, empty in
            if empty {
                route = nil
                undoTarget = nil
            }
        }
        .sheet(item: $route) { sheet in
            Group {
                switch sheet {
                case .currency: CurrencySheet(ledger: ledger)
                case .edit(let purchase): EditSheet(ledger: ledger, purchase: purchase)
                case .about: AboutSheet(ledger: ledger)
                case .spending: SpendingSheet(ledger: ledger)
                }
            }
            .tint(.accentColor)
            .modifier(PrivacyCover())
        }
        .alert("Couldn’t finish", isPresented: showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .confirmationDialog("Undo this expense?", isPresented: confirmingUndo,
                            titleVisibility: .visible, presenting: undoTarget) { purchase in
            Button("Undo expense", role: .destructive) {
                change(.undo(purchase, UUID()))
            }
            Button("Cancel", role: .cancel) { }
        } message: { purchase in
            Text("\(purchase.item) · \(purchase.price) will be removed from spending. Its history will be kept.")
        }
    }

    private func content(_ snapshot: LedgerSnapshot) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header(snapshot)
                VStack(spacing: 24) {
                    if !snapshot.pending.isEmpty {
                        recovery(snapshot)
                    }
                    entryCard(snapshot)
                    recent(snapshot.purchases)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .padding(.top, -28)
            }
        }
        .background(alignment: .top) { Color.pine.frame(height: 90).ignoresSafeArea(edges: .top) }
        .scrollDismissesKeyboard(.interactively)
        .disabled(ledger.isBusy)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = nil }.accessibilityIdentifier("finishTyping")
            }
        }
    }

    private func header(_ snapshot: LedgerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Wordmark()
                Spacer()
                Button {
                    focused = nil
                    route = .spending
                } label: {
                    ViewThatFits {
                        Label("Spending", systemImage: "chart.bar.fill").fixedSize()
                        Image(systemName: "chart.bar.fill")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.white.opacity(0.13), in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("View spending")
                .accessibilityIdentifier("showSpending")
                Button { route = .about } label: {
                    Image(systemName: "info.circle")
                        .font(.title3).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("About this ledger")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Spent today")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.mist)
                if let totals = try? snapshot.totals(on: today) {
                    if totals.isEmpty {
                        todayAmount(0, currency: snapshot.currency)
                    } else {
                        ForEach(totals.keys.sorted(by: { $0.code < $1.code }), id: \.code) { currency in
                            if let value = totals[currency] { todayAmount(value, currency: currency) }
                        }
                    }
                    if snapshot.pending.contains(where: { $0.paidDay == today }) {
                        Text("Pending expenses excluded").font(.caption).foregroundStyle(Color.mist)
                    }
                } else {
                    Text("Total unavailable").font(.headline)
                }
            }
            .foregroundStyle(.white)
            .padding(.trailing, 78)
        }
        .padding(.leading, 24).padding(.trailing, 12)
        .padding(.top, 8).padding(.bottom, 64)
        .background { Landscape() }
    }

    private func todayAmount(_ amount: Int64, currency: LedgerCurrency?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(currency?.formatted(amount) ?? "0")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityIdentifier("todayAmount")
            if let currency {
                Text(currency.code).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mist)
            }
        }
    }

    private func entryCard(_ snapshot: LedgerSnapshot) -> some View {
        VStack(spacing: 16) {
            EntryForm(title: "New expense", fields: $input, currency: snapshot.currency,
                      focus: $focused, today: today)
            Button {
                focused = nil
                let draft = input.draft
                do {
                    try draft.validate()
                    if let currency = snapshot.currency { _ = try draft.minorUnits(in: currency) }
                } catch {
                    notice = error.localizedDescription
                    return
                }
                change(.add(draft)) {
                    input = EntryFields()
                    if ledger.snapshot?.currency == nil {
                        route = .currency
                    } else {
                        UIAccessibility.post(notification: .announcement, argument: "Expense saved.")
                    }
                }
            } label: {
                Label("Add expense", systemImage: "plus")
            }
            .buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("addExpense")
        }
        .padding(18)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.055), radius: 14, y: 6)
    }

    private func recovery(_ snapshot: LedgerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(snapshot.currency == nil ? "Choose your currency" : "Unfinished expenses")
                .font(.headline)
            ForEach(snapshot.pending) { draft in
                HStack {
                    Text(draft.item).fontWeight(.medium)
                    Spacer()
                    Text(draft.amount).monospacedDigit()
                    Menu {
                        Button("Discard", role: .destructive) { change(.discard(draft.id)) }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Options for \(draft.item)")
                }
            }
            Button(snapshot.currency == nil ? "Choose currency" : "Retry save") {
                if let currency = snapshot.currency {
                    change(.confirm(currency))
                } else {
                    route = .currency
                }
            }
            .buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("resumeSave")
        }
        .padding(18)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 24))
    }

    private func recent(_ purchases: [Purchase]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text("Expenses").font(.title3.bold()).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            if purchases.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.title2).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .background(.quaternary, in: Circle()).accessibilityHidden(true)
                    Text("Your saved expenses will appear here.")
                        .foregroundStyle(.secondary).font(.subheadline)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(purchases) { purchase in
                    ExpenseRow(purchase: purchase, today: today) {
                        focused = nil
                        route = .edit(purchase)
                    } undo: {
                        focused = nil
                        undoTarget = purchase
                    }
                    Divider()
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var showingError: Binding<Bool> {
        Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
    }

    private var confirmingUndo: Binding<Bool> {
        Binding(get: { undoTarget != nil }, set: { if !$0 { undoTarget = nil } })
    }

    private func refreshDay() {
        let now = PurchaseDay.key(Date())
        if input.day == today && input.item.isEmpty && input.amount.isEmpty { input.day = now }
        today = now
    }

    private func change(_ command: LedgerSession.Change, success: @escaping () -> Void = {}) {
        guard !ledger.isBusy else { return }
        Task {
            do {
                try await ledger.apply(command)
                success()
            } catch {
                notice = error.localizedDescription
            }
        }
    }
}

private struct ExpenseRow: View {
    let purchase: Purchase
    let today: String
    let edit: () -> Void
    let undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    title.fixedSize()
                    Spacer(minLength: 12)
                    price.fixedSize()
                }
                VStack(alignment: .leading) { title; price }
            }
            HStack {
                Text(dayLabel(purchase.paidDay, today: today))
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button("Edit", action: edit).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("editExpense")
                Button("Undo", action: undo).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("undoExpense")
            }
            .font(.subheadline.weight(.medium))
        }
        .padding(.top, 12).padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        Text(purchase.item).font(.headline)
    }

    private var price: some View {
        Text(purchase.price).font(.body.weight(.semibold)).monospacedDigit()
    }
}
