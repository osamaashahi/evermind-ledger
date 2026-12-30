import SwiftUI

/// Starters fill the composer. Only its explicit action can send a message.
struct ConversationWelcome: View {
    static let todayQuestion = "How much did I spend today?"

    let showExamples: Bool
    let fill: (String) -> Void

    var body: some View {
        VStack(spacing: 26) {
            Text("What did you spend?")
                .font(.title.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if showExamples {
                VStack(spacing: 0) {
                    example("Bought milk for 220 and bread for 150", symbol: "cart", id: "starterSentence")
                    separator
                    example("Coffee 4", symbol: "cup.and.saucer", id: "starterPurchase")
                    separator
                    example("Milk 200, Bread ?", symbol: "basket", id: "starterMixed")
                    separator
                    example(Self.todayQuestion, symbol: "calendar", id: "starterToday")
                }
                .frame(maxWidth: 364)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
    }

    private var separator: some View {
        Divider().padding(.leading, 36)
    }

    private func example(_ value: String, symbol: String, id: String) -> some View {
        Button { fill(value) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .frame(width: 24)
                    .foregroundStyle(Color.accentColor)
                Text(verbatim: value)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 14)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value)
        .accessibilityHint("Copy to the message field")
        .accessibilityIdentifier(id)
    }
}
