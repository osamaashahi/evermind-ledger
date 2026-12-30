import SwiftUI

struct ChatComposer: View {
    let snapshot: LedgerSnapshot
    @Binding var text: String
    let input: ChatInput
    let sending: Bool
    let focus: FocusState<Bool>.Binding
    let submit: () -> Void
    let manual: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let active = ready || sending
        let label = active ? action : "Send message"
        VStack(spacing: 4) {
            // The arrow can commit shorthand immediately. Always show the
            // exact effect above the field, even for a long list of items.
            if active {
                HStack(spacing: 4) {
                    preview(label)
                    if focus.wrappedValue { hideKeyboard }
                }
                .padding(.leading, 10)
            }

            HStack(alignment: .bottom, spacing: 2) {
                Button(action: manual) {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .accessibilityLabel("Enter an expense manually")

                TextField("Expense or question", text: $text, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...(typeSize.isAccessibilitySize || heightClass == .compact ? 2 : 4))
                    .focused(focus)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                    .onSubmit { focus.wrappedValue = false }
                    .padding(.vertical, 9)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("chatInput")

                if !active && focus.wrappedValue {
                    hideKeyboard
                } else if !active, let currency = snapshot.currency, !typeSize.isAccessibilitySize {
                    Text(currency.code)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                } else {
                    sendButton(label, active: active)
                }
            }
            .padding(4)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, heightClass == .compact ? 4 : 10)
        .background(Color.conversation)
    }

    private var hideKeyboard: some View {
        Button { focus.wrappedValue = false } label: {
            Image(systemName: "keyboard.chevron.compact.down")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Dismiss keyboard")
    }

    private func preview(_ label: String) -> some View {
        let limit: CGFloat = heightClass == .compact ? 60 : 112
        let copy = Text(verbatim: label)
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .vertical) {
            copy
            ScrollView { copy.padding(.trailing, 8) }
                .frame(height: limit)
                .scrollIndicators(.visible)
        }
        .frame(maxHeight: limit)
        .accessibilityHidden(true) // The arrow reads the complete preview.
    }

    private func sendButton(_ label: String, active: Bool) -> some View {
        Button(action: submit) {
            Group {
                if sending {
                    ProgressView().tint(Color.conversation)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.conversation)
                }
            }
            .frame(width: 36, height: 36)
            .background(Color.primary.opacity(active ? 1 : 0.28), in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .disabled(!ready)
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
        case .interpret: return "Review expenses"
        case .review: return "Review message"
        }
    }
}
