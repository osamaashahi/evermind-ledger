import SwiftUI

struct ChatComposer: View {
    let snapshot: LedgerSnapshot
    @Binding var text: String
    let input: ChatInput
    let sending: Bool
    let focus: FocusState<Bool>.Binding
    let submit: () -> Void
    let manual: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if text.isEmpty && !focus.wrappedValue {
                HStack {
                    Text("New message").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    if let currency = snapshot.currency {
                        Text(currency.code).font(.footnote.bold()).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button(action: manual) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Color.lagoon.opacity(0.12), in: Circle())
                }
                .accessibilityLabel("Enter an expense manually")
                TextField("Expense or question", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused(focus)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.send)
                    .onSubmit { if ready { submit() } }
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 22))
                    .accessibilityIdentifier("chatInput")
            }
            if ready || sending {
                Button(action: submit) {
                    HStack(spacing: 10) {
                        Text(action).font(.subheadline.bold()).multilineTextAlignment(.leading)
                        Spacer(minLength: 6)
                        if sending { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.up").fontWeight(.semibold) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(minHeight: 46)
                    .foregroundStyle(.white)
                    .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 17))
                }
                .disabled(sending)
                .accessibilityLabel(action)
                .accessibilityIdentifier("sendMessage")
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(Color.paper)
        .overlay(alignment: .top) { Divider() }
    }

    private var ready: Bool {
        !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var action: String {
        switch ConversationParser.parse(input, known: snapshot.knownNames) {
        case .entries(let entries):
            var saving: [String] = []
            var waiting: [String] = []
            for entry in entries {
                if let amount = entry.amount {
                    if let currency = input.currency, let value = try? input.format.minorUnits(amount, currency: currency) {
                        saving.append("\(entry.item) \(currency.code) \(currency.formatted(value))")
                    } else {
                        saving.append("\(entry.item) \(amount)")
                    }
                } else { waiting.append(entry.item) }
            }
            var actions: [String] = []
            if !saving.isEmpty {
                let verb = input.currency == nil ? "Choose currency for" : "Save"
                actions.append("\(verb) \(saving.joined(separator: ", "))")
            }
            if !waiting.isEmpty { actions.append("Add price later for \(waiting.joined(separator: ", "))") }
            return actions.joined(separator: " · ")
        case .query: return "Check spending"
        case .number: return "Choose an expense"
        case .review: return "Review message"
        case .interpret: return "Send for on-device review"
        }
    }
}
