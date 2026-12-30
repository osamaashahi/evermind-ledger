import SwiftUI

enum EntryField: Hashable {
    case item, amount
}

struct EntryFields {
    private var operationID = UUID()
    private var format = AmountFormat()
    var item = "" { didSet { if item != oldValue { operationID = UUID() } } }
    var amount = "" {
        didSet {
            if amount != oldValue { operationID = UUID() }
            if oldValue.isEmpty { format = AmountFormat() }
        }
    }
    var day = PurchaseDay.key(Date()) { didSet { if day != oldValue { operationID = UUID() } } }

    init() {}

    init(_ purchase: Purchase) {
        item = purchase.item
        amount = purchase.currency.formatted(purchase.amountMinor)
        day = purchase.paidDay
    }

    var draft: PurchaseDraft {
        PurchaseDraft(id: operationID, item: item, amount: amount, format: format, paidDay: day)
    }

    var sample: String {
        Decimal(1234).formatted(.number.precision(.fractionLength(0)))
    }
}

extension Purchase {
    var price: String { "\(currency.code) \(currency.formatted(amountMinor))" }
}

func dayLabel(_ key: String, today: String) -> String {
    if key == today { return "Today" }
    guard let date = PurchaseDay.date(key) else { return key }
    return date.formatted(.dateTime.locale(Locale(identifier: "en")).day().month(.abbreviated).year())
}

struct LedgerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.actionBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(!enabled ? 0.55 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

struct EntryForm: View {
    let title: String
    @Binding var fields: EntryFields
    let currency: LedgerCurrency?
    var focus: FocusState<EntryField?>.Binding
    let today: String
    var editing = false
    @State private var choosingDate = false

    var body: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    heading
                    Spacer(minLength: 6)
                    dateButton
                }
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    dateButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            input(symbol: "tag") {
                TextField("What did you buy?", text: $fields.item)
                    .focused(focus, equals: .item)
                    .accessibilityLabel("Item")
                    .accessibilityIdentifier("itemInput")
                    .submitLabel(.next)
                    .onSubmit { focus.wrappedValue = .amount }
            }
            input(symbol: "banknote") {
                TextField("Amount", text: $fields.amount)
                    .focused(focus, equals: .amount)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier(editing ? "editAmountInput" : "amountInput")
                    .accessibilityHint("Number format, for example \(fields.sample)")
                if let currency {
                    Text(currency.code).font(.subheadline.bold()).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $choosingDate) {
            NavigationStack {
                DatePicker("Purchase date", selection: Binding(
                    get: { min(PurchaseDay.date(fields.day) ?? Date(), Date.now) },
                    set: { fields.day = PurchaseDay.key($0) }
                ), in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "en"))
                .padding(.horizontal)
                .navigationTitle("Purchase date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { choosingDate = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .modifier(PrivacyCover())
        }
    }

    private var heading: some View {
        Text(title).font(.title3.bold()).fixedSize(horizontal: true, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var dateButton: some View {
        Button {
            focus.wrappedValue = nil
            choosingDate = true
        } label: {
            Label(dayLabel(fields.day, today: today), systemImage: "calendar")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Color.actionBlue.opacity(0.10), in: Capsule())
                .frame(minHeight: 44)
                .fixedSize()
        }
        .accessibilityLabel("Purchase date, \(dayLabel(fields.day, today: today))")
    }

    private func input<Control: View>(symbol: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22)
                .foregroundStyle(.secondary).accessibilityHidden(true)
            control()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
    }
}
