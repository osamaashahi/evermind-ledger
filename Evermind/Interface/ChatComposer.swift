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
        VStack(spacing: 9) {
            HStack(alignment: .bottom, spacing: 10) {
                Button(action: manual) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 46, height: 46)
                        .background(Color.accentColor.opacity(0.12), in: Circle())
                }
                .accessibilityLabel("Enter an expense manually")

                HStack(spacing: 8) {
                    TextField("Expense or question", text: $text, axis: .vertical)
                        .lineLimit(1...4)
                        .focused(focus)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.send)
                        .onSubmit { if ready { submit() } }
                        .padding(.vertical, 11)
                        .accessibilityIdentifier("chatInput")
                    if focus.wrappedValue {
                        Button { focus.wrappedValue = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Dismiss keyboard")
                    } else if text.isEmpty, let currency = snapshot.currency {
                        Text(currency.code)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .padding(.trailing, 10)
                    }
                }
                .padding(.leading, 16).padding(.trailing, 6)
                .frame(minHeight: 46)
                .background(Color.paper, in: RoundedRectangle(cornerRadius: 23))
                .overlay { RoundedRectangle(cornerRadius: 23).stroke(.secondary.opacity(0.24), lineWidth: 1) }
            }
            if ready || sending {
                // Keep the entire purchase preview available even for a long
                // list or an accessibility font size, without pushing out the field.
                let label = action
                ViewThatFits(in: .vertical) {
                    sendButton(label).fixedSize(horizontal: false, vertical: true)
                    longPreview(label)
                }
                .frame(maxHeight: 132)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.conversation)
    }

    private func longPreview(_ label: String) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            ScrollView {
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .accessibilityHidden(true)
            .frame(height: 132)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 18))

            Button(action: submit) {
                sendIcon
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.white)
                    .background(Color.lagoon, in: Circle())
            }
            .disabled(sending)
            .accessibilityLabel(label)
            .accessibilityIdentifier("sendMessage")
        }
    }

    @ViewBuilder private var sendIcon: some View {
        if sending { ProgressView().tint(.white) }
        else { Image(systemName: "arrow.up").fontWeight(.semibold) }
    }

    private func sendButton(_ label: String) -> some View {
        Button(action: submit) {
            HStack(spacing: 10) {
                Text(label)
                    .font(.subheadline.bold())
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                sendIcon
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 46)
            .foregroundStyle(.white)
            .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 20))
        }
        .disabled(sending)
        .accessibilityLabel(label)
        .accessibilityIdentifier("sendMessage")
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
