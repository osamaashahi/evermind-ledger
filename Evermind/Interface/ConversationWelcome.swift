import SwiftUI

/// Starters fill the composer. Only its explicit action can send a message.
struct ConversationWelcome: View {
    static let todayQuestion = "How much did I spend today?"

    let showExamples: Bool
    let fill: (String) -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 10) {
                if showExamples {
                    Landscape(vignette: true)
                        .frame(width: 112, height: 112)
                        .clipShape(Circle())
                        .padding(.bottom, 10)
                }
                Text("What did you buy?")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Tell me in a sentence. I’ll show you the items and total before you save.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 310)
            }
            .multilineTextAlignment(.center)

            if showExamples {
                VStack(spacing: 10) {
                    example("Bought milk for 220 and bread for 150", symbol: "cart", id: "starterSentence")
                    example("Coffee 4", symbol: "cup.and.saucer", id: "starterPurchase")
                    example("Milk 200, Bread ?", symbol: "basket", id: "starterMixed")
                    example(Self.todayQuestion, symbol: "calendar", id: "starterToday")
                }
                .frame(maxWidth: 380)
            }
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
    }

    private func example(_ value: String, symbol: String, id: String) -> some View {
        Button { fill(value) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .frame(minWidth: 24)
                    .foregroundStyle(Color.accentColor)
                Text(value)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(minHeight: 52)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value)
        .accessibilityHint("Copy to the message field")
        .accessibilityIdentifier(id)
    }
}
