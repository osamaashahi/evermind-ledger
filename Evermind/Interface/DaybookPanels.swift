import SwiftUI

struct DaybookSheetTitle: View {
    let title: String
    var editQuestion: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.journal(.title)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let editQuestion {
                Button(action: editQuestion) {
                    Image(systemName: "pencil").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Edit question").accessibilityIdentifier("editQuestion")
            }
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
                Button("Trends") { perform(.sheet(.trends)) }.accessibilityIdentifier("trends")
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

struct JournalCalendar: View {
    let selected: String
    let pick: (String) -> Void
    var body: some View {
        ScrollView {
            VStack {
                DaybookSheetTitle(title: "Browse by date")
                DatePicker("Date", selection: Binding(
                    get: { min(PurchaseDay.date(selected) ?? .now, .now) },
                    set: { pick(PurchaseDay.key($0)) }
                ), in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
            }.padding(20)
        }
        .presentationDetents([.height(526), .large])
        .presentationBackground(Color.conversation)
    }
}
