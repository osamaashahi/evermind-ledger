import SwiftUI

/// Starters fill the composer. Only its explicit action can send a message.
struct ConversationWelcome: View {
    static let todayQuestion = "How much did I spend today?"

    let showExamples: Bool
    let fill: (String) -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 16) {
                JournalLandscape()
                    .frame(maxWidth: 380)
                    .accessibilityHidden(true)
                Text("What did you spend?")
                    .font(.journal(.title)).foregroundStyle(Color.daybookInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }

            if showExamples {
                VStack(spacing: 9) {
                    example("Bought milk for 220 and bread for 150", id: "starterSentence")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) { shortExamples }.fixedSize()
                        VStack(spacing: 9) { shortExamples }
                    }
                    example(Self.todayQuestion, id: "starterToday")
                }
                .frame(maxWidth: 400)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var shortExamples: some View {
        example("Coffee 4", id: "starterPurchase")
        example("Milk 200, Bread ?", id: "starterMixed")
    }

    private func example(_ value: String, id: String) -> some View {
        Button { fill(value) } label: {
            Text(verbatim: value)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .font(.journalItalic(.body)).foregroundStyle(Color.journalBody)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(Color.chatSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.journalRule)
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
