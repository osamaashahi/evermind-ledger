import SwiftUI

/// One optional prompt for the whole list. Closing it leaves the composer intact.
struct QuantityReminderSheet: View {
    let reminders: [QuantityReminder]
    let input: ChatInput
    let entryCount: Int
    @Binding var error: String?
    let submit: ([Int: String]) -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var fields: [Int: String] = [:]
    @FocusState private var focus: Int?

    private var hasValue: Bool {
        fields.values.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(spacing: 14) {
            DaybookSheetTitle(title: reminders.count == 1 ? "Add quantity?" : "Add quantities?")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(reminders) { reminder in
                        row(reminder)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Color.accentColor) }
                }
            }
            Button(hasValue ? (entryCount == 1 ? "Save entry" : "Save \(entryCount) entries") :
                    (entryCount == 1 ? "Save without quantity" : "Skip and save \(entryCount) entries")) {
                var quantities: [Int: String] = [:]
                for reminder in reminders {
                    do {
                        quantities[reminder.id] = try canonicalQuantity(fields[reminder.id] ?? "", item: reminder.entry.item)
                    } catch {
                        self.error = "\(reminder.entry.item) · \(error.localizedDescription)"
                        focus = reminder.id
                        return
                    }
                }
                submit(quantities)
            }
            .buttonStyle(LedgerButtonStyle())
            .accessibilityIdentifier("saveQuantities")
        }
        .padding(.horizontal, 21).padding(.top, 13).padding(.bottom, 18)
        .foregroundStyle(Color.daybookInk)
        .presentationDetents(size.isAccessibilitySize || reminders.count > 3
            ? [.large] : [.height(CGFloat(160 + 126 * reminders.count)), .large])
        .presentationCornerRadius(25)
        .onChange(of: fields) { error = nil }
    }

    private func row(_ reminder: QuantityReminder) -> some View {
        let entry = reminder.entry
        let text = Binding(get: { fields[reminder.id] ?? "" }, set: { fields[reminder.id] = $0 })
        let label = [entry.item, entry.variety, entry.shop].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: label).font(.body.weight(.medium))
                Spacer()
                if let price = entry.amount {
                    Text(verbatim: [input.currency?.code, price].compactMap { $0 }.joined(separator: " "))
                        .monospacedDigit().layoutPriority(1)
                }
            }
            HStack {
                TextField(quantityPrompt(for: entry.item), text: text)
                    .focused($focus, equals: reminder.id)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { focus = nil }
                    .accessibilityLabel("Quantity for \(entry.item)")
                    .accessibilityIdentifier("reminderQuantity-\(reminder.id)")
                    .ledgerInput(focused: focus == reminder.id)
                if let previous = reminder.previous {
                    Button("Use last · \(localizedQuantity(previous))") {
                        text.wrappedValue = localizedQuantity(previous)
                        focus = nil
                    }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityHint("Use the last recorded quantity")
                    .accessibilityIdentifier("useQuantity-\(reminder.id)")
                }
            }
        }
    }
}
