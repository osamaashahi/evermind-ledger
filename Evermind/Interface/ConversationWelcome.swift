import SwiftUI

/// Starters fill the composer. Only its explicit action can send a message.
struct ConversationWelcome: View {
    static let todayQuestion = "How much did I spend today?"

    let showExamples: Bool
    let fill: (String) -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 16) {
                mark
                Text("What did you spend?")
                    .font(.title.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }

            if showExamples {
                VStack(spacing: 9) {
                    example("Bought milk for 220 and bread for 150", symbol: "cart", id: "starterSentence")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) { shortExamples }.fixedSize()
                        VStack(spacing: 9) { shortExamples }
                    }
                    example(Self.todayQuestion, symbol: "calendar", id: "starterToday")
                }
                .frame(maxWidth: 400)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    // The app icon's three lines, with the dot in the conversation accent.
    private var mark: some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule().frame(width: 36, height: 6)
            HStack(spacing: 6) {
                Capsule().frame(width: 24, height: 6)
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
            }
            Capsule().frame(width: 36, height: 6)
        }
        .foregroundStyle(.primary)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var shortExamples: some View {
        example("Coffee 4", symbol: "cup.and.saucer", id: "starterPurchase")
        example("Milk 200, Bread ?", symbol: "basket", id: "starterMixed")
    }

    private func example(_ value: String, symbol: String, id: String) -> some View {
        Button { fill(value) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.accentColor)
                Text(verbatim: value)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Color.chatSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value)
        .accessibilityHint("Copy to the message field")
        .accessibilityIdentifier(id)
    }
}
