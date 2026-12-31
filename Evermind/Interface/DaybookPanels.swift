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
    let perform: (JournalAction) -> Void
    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode

    var body: some View {
        HStack(spacing: 0) {
            if page == .day {
                (Text(EvermindApp.displayName) + Text(".").foregroundColor(.journalAccent))
                    .font(.journalItalic(.largeTitle)).tracking(-1.2)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel(EvermindApp.displayName).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("daybookTitle")
            } else {
                Button { perform(.page(.day)) } label: {
                    Label(EvermindApp.displayName, systemImage: "chevron.left").frame(minHeight: 44)
                }
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("backToDaybook")
            }
            Spacer(minLength: 0)
            Button { perform(.sheet(.recent)) } label: {
                Image(systemName: "clock.arrow.circlepath").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Recent questions").accessibilityIdentifier("recentQuestions")
            Menu {
                Button("All entries") { perform(.page(.all)) }.accessibilityIdentifier("menuEntries")
                Button("Price book") { perform(.sheet(.book)) }.accessibilityIdentifier("priceBook")
                Button("Pending (\(pending))") { perform(.page(.pending)) }
                Button("Browse by date") { perform(.sheet(.dates)) }
                Button("Filter spending") { perform(.sheet(.allSpending)) }.accessibilityIdentifier("showSpending")
                Divider()
                Button("Conversations") { perform(.page(.chat)) }.accessibilityIdentifier("conversations")
                Picker("Appearance", selection: $appearance) {
                    ForEach(DaybookAppearance.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }.pickerStyle(.menu)
                Button("Currency and settings") { perform(.sheet(.about)) }.accessibilityIdentifier("settings")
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
    let recent: Bool
    let select: (JournalAction) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                DaybookSheetTitle(title: recent ? "Recent questions" : "Ask \(EvermindApp.displayName)")
                JournalLandscape()
                    .padding(.vertical, 6)
                if recent {
                    let history = snapshot.messages.reversed().filter { $0.query != nil }
                    if history.isEmpty {
                        Text("Your questions and their original answers will appear here.")
                            .font(.subheadline).foregroundStyle(Color.journalMuted).padding(.vertical, 12)
                        starters
                    } else {
                        ForEach(history) { message in
                            Button {
                                select(.page(.message(message.id)))
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(verbatim: message.input.text)
                                    Text(dayLabel(message.input.day, today: PurchaseDay.key(.now)))
                                        .font(.caption).foregroundStyle(Color.journalMuted)
                                }
                                .multilineTextAlignment(.leading)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pastQuestion")
                            Color.journalRule.frame(height: 1)
                        }
                    }
                } else { starters }
            }
            .padding(21)
            .foregroundStyle(Color.daybookInk)
        }
        .presentationBackground(Color.conversation)
        .presentationDetents([.large])
    }

    @ViewBuilder private var starters: some View {
        heading("Choose a question to try")
        let last = snapshot.purchases.first { $0.quantity != nil } ?? snapshot.purchases.first
        example("How much did I pay for \(last?.item ?? "milk") last time?", id: "askLast")
        example("How much on milk and bread?", id: "askPair")
        example(ConversationWelcome.todayQuestion, id: "askToday")
        example("What did I spend yesterday?", id: "askYesterday")
        example("Is milk getting more expensive?", id: "askTrend")
        example("How often did I buy coffee?", id: "askFrequency")
        heading("Or log a purchase")
        example("Tea 180", id: "exampleTea")
        example("Bought 2L milk for 410 and bread for 150", id: "exampleMilk")
        example("Rice 490, eggs ?", id: "examplePending")
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.journalMeta(.caption)).tracking(0.8).textCase(.uppercase)
            .foregroundStyle(Color.journalBody).padding(.vertical, 10)
    }

    private func example(_ text: String, id: String) -> some View {
        Group {
            Button { select(.example(text)) } label: {
                HStack(spacing: 10) {
                    Text(verbatim: text).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "arrow.turn.down.left").font(.caption).foregroundStyle(Color.accentColor)
                }
                .padding(.vertical, 8)
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .font(.subheadline.weight(.medium)).buttonStyle(.plain).accessibilityIdentifier(id)
            Color.journalRule.frame(height: 1)
        }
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
