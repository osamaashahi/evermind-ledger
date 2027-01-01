import SwiftUI

struct DaybookSheetTitle: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.journal(.title)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Close")
        }
        .foregroundStyle(Color.daybookInk)
    }
}

struct JournalBar: View {
    let page: JournalPage
    let pending: Int
    let compactTotal: String?
    let backTitle: String
    let back: () -> Void
    let perform: (JournalAction) -> Void
    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode

    var body: some View {
        HStack(spacing: 0) {
            if let compactTotal {
                Button { perform(.sheet(.spending)) } label: {
                    Text(verbatim: compactTotal)
                        .font(.journal(.headline)).monospacedDigit()
                        .lineLimit(2).minimumScaleFactor(0.8)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("compactDayTotal")
                .accessibilityHint("See the expenses included in this total")
            } else if page == .day {
                (Text(EvermindApp.displayName) + Text(".").foregroundColor(.journalAccent))
                    .font(.journalItalic(.largeTitle)).tracking(-1.2)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel(EvermindApp.displayName).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("daybookTitle")
            } else {
                Button(action: back) {
                    Label(backTitle, systemImage: "chevron.left").frame(minHeight: 44)
                }
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("backToDaybook")
            }
            Spacer(minLength: 0)
            Menu {
                Button("All expenses") { perform(.page(.all)) }.accessibilityIdentifier("menuEntries")
                Button("Price book") { perform(.sheet(.book)) }.accessibilityIdentifier("priceBook")
                Button("Pending (\(pending))") { perform(.page(.pending)) }
                Button("Browse by date") { perform(.sheet(.dates)) }
                Button("Spending") { perform(.sheet(.allSpending)) }.accessibilityIdentifier("showSpending")
                Divider()
                Picker("Appearance", selection: $appearance) {
                    ForEach(DaybookAppearance.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }.pickerStyle(.menu)
                Button("Settings") { perform(.sheet(.about)) }.accessibilityIdentifier("settings")
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("\(EvermindApp.displayName) menu").accessibilityIdentifier("daybookMenu")
        }
        .font(.body.weight(.medium))
        .foregroundStyle(Color.daybookInk)
        .padding(.leading, 22).padding(.trailing, 10)
        .padding(.vertical, 6)
    }
}

struct DaybookQuestions: View {
    let snapshot: LedgerSnapshot
    let ledger: LedgerSession
    @State private var text = ""
    @State private var answer: SpendingQuery?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DaybookSheetTitle(title: "Ask \(EvermindApp.displayName)")
                if let answer {
                    SpendingResult(ledger: ledger, query: answer, question: text)
                    Button("New question") {
                        self.answer = nil
                        text = ""
                        focused = true
                    }.buttonStyle(LedgerButtonStyle()).accessibilityIdentifier("newQuestion")
                } else {
                    TextField("What did I spend on coffee?", text: $text)
                        .focused($focused).submitLabel(.search).onSubmit { lookup(text) }
                        .autocorrectionDisabled().accessibilityIdentifier("questionInput")
                        .ledgerInput(focused: focused).contentShape(Rectangle())
                        .simultaneousGesture(TapGesture().onEnded { focused = true })
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("Check spending") { lookup(text) }
                            .buttonStyle(LedgerButtonStyle()).accessibilityIdentifier("lookup")
                    }
                    Text("Examples").font(.journalMeta(.caption)).textCase(.uppercase)
                        .foregroundStyle(Color.journalMuted).padding(.top, 10)
                    let last = snapshot.purchases.first { $0.quantity != nil } ?? snapshot.purchases.first
                    example("How much did I pay for \(last?.item ?? "milk") last time?", id: "askLast")
                    example("How much did I spend today?", id: "askToday")
                    example("What did I spend yesterday?", id: "askYesterday")
                    example("How much did I spend this month?", id: "askMonth")
                }
            }
            .padding(21).foregroundStyle(Color.daybookInk)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
    }

    private func lookup(_ value: String) {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        focused = false
        text = value
        let input = ChatInput(text: value, currency: snapshot.currency)
        answer = ConversationParser.lookup(input, known: snapshot.knownNames)
    }

    @ViewBuilder private func example(_ title: String, id: String) -> some View {
        Button { lookup(title) } label: {
            Text(verbatim: title).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
        Color.journalRule.frame(height: 1)
    }
}

struct JournalCalendar: View {
    let selected: String
    let pick: (String) -> Void
    @State private var date = Date()
    var body: some View {
        ScrollView {
            VStack {
                DaybookSheetTitle(title: "Browse by date")
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Button("View entries") { pick(PurchaseDay.key(date)) }.buttonStyle(LedgerButtonStyle())
            }.padding(20)
        }
        .onAppear { date = min(PurchaseDay.date(selected) ?? .now, .now) }
        .presentationDetents([.height(526), .large])
        .presentationBackground(Color.conversation)
    }
}
